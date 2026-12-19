# IE310 - Multiple Linear Regression (Eray)
# Run from the repository root: source("R/02_regression.R")
# Base R plus MASS (a recommended package that ships with R) for glm.nb.
# Holdout (2025-11..2026-10) is never used for variable, transformation or
# model selection. It is touched only in section 9, after the model is fixed.

input <- "data/processed/master_dataset.csv"
if (!file.exists(input)) stop("Open the GitHub project root in RStudio first.")
if (!requireNamespace("MASS", quietly = TRUE)) stop("Package MASS is required (ships with R).")
d <- read.csv(input, fileEncoding = "UTF-8-BOM",
              na.strings = c("", "NA"), check.names = FALSE)
d$month <- as.Date(paste0(d$month, "-01"))
expected <- seq(as.Date("2010-01-01"), as.Date("2026-10-01"), by = "month")
stopifnot(nrow(d) == 202L, identical(d$month, expected), !anyNA(d$companies_founded))

out <- "results/regression"
dir.create(out, recursive = TRUE, showWarnings = FALSE)
test_start <- as.Date("2025-11-01")
log_lines <- character()
note <- function(...) {
  txt <- paste0(...)
  log_lines <<- c(log_lines, txt)
  cat(txt, "\n")
}

# ---------------------------------------------------------------------------
# 1. Predictors and publication lags
# ---------------------------------------------------------------------------
# Forecast origin: around the 11th of month t, forecasting the total number of
# companies founded in month t. Only information published by then is used:
#   lag 1: TOBB counts (t-1, published early t), TUIK confidence indices
#          (published within the reference month), CPI/inflation (3rd of t),
#          market rates (policy rate; real time).
#   lag 2: industrial production and unemployment (TUIK publishes about
#          40 days after the reference month).
# Release timing should be re-checked against TUIK/TCMB calendars; it was not
# verified against archived release dates (no real-time vintages are used).
#
# commercial_credit_volume is excluded: it covers only 2024-06..2026-10
# (29 months, at most 17 training months). See docs/HANDOFF_2026-12-18.md.
# Series starting in 2014 (real-sector confidence, commercial loan rate,
# USD/TRY, capacity utilization) are only used in the sensitivity model of
# section 10 so the main sample keeps 2011-2025.
lagv <- function(x, k) c(rep(NA, k), head(x, -k))
y <- d$companies_founded
ip_yoy <- 100 * (d$industrial_production / lagv(d$industrial_production, 12) - 1)

d$log_y <- log(y)
d$trend <- seq_len(nrow(d)) / 12  # years since 2010-01
d$month_f <- factor(format(d$month, "%m"), levels = sprintf("%02d", 1:12), labels = month.abb)
d$log_y_l1 <- lagv(d$log_y, 1)
d$log_y_l12 <- lagv(d$log_y, 12)
d$y_l1 <- lagv(y, 1)
d$y_l12 <- lagv(y, 12)
d$econ_conf_l1 <- lagv(d$economic_confidence, 1)
d$cons_conf_l1 <- lagv(d$consumer_confidence, 1)
d$inflation_l1 <- lagv(d$inflation_yoy, 1)
d$policy_rate_l1 <- lagv(d$policy_rate, 1)
d$log_closed_l1 <- lagv(log(d$companies_closed), 1)
d$ip_yoy_l2 <- lagv(ip_yoy, 2)
d$unemp_l2 <- lagv(d$unemployment_rate_sa, 2)
# 2014+ series for the sensitivity check only
d$real_conf_l1 <- lagv(d$real_sector_confidence, 1)
d$loan_rate_l1 <- lagv(d$commercial_loan_interest, 1)
d$cap_util_l1 <- lagv(d$capacity_utilization, 1)

# ---------------------------------------------------------------------------
# 2. Candidate models (nested) and common training sample
# ---------------------------------------------------------------------------
f <- list(
  M0_trend_season = log_y ~ trend + month_f,
  M1_expectations = log_y ~ trend + month_f + econ_conf_l1 + cons_conf_l1,
  M2_macro = log_y ~ trend + month_f + econ_conf_l1 + cons_conf_l1 +
    inflation_l1 + policy_rate_l1 + ip_yoy_l2 + unemp_l2 + log_closed_l1,
  M3_dynamic = log_y ~ trend + month_f + econ_conf_l1 + cons_conf_l1 +
    inflation_l1 + policy_rate_l1 + ip_yoy_l2 + unemp_l2 + log_closed_l1 +
    log_y_l1 + log_y_l12
)
needed <- unique(unlist(lapply(f, all.vars)))
# Missing values are handled only over the selected columns.
usable <- complete.cases(d[needed])
train <- d[usable & d$month < test_start, ]
test <- d[d$month >= test_start, ]
stopifnot(nrow(test) == 12L, all(complete.cases(test[needed])))
note("Common training sample: ", format(min(train$month), "%Y-%m"), " to ",
     format(max(train$month), "%Y-%m"), " (", nrow(train), " months)")
note("Holdout: ", format(min(test$month), "%Y-%m"), " to ",
     format(max(test$month), "%Y-%m"), " (12 months, not used for selection)")

fits <- lapply(f, function(fm) do.call("lm", list(formula = fm, data = quote(train))))
# BIC-based backward elimination from the largest model (training only).
step_fit <- step(fits$M3_dynamic, direction = "backward", k = log(nrow(train)),
                 scope = list(lower = ~ trend + month_f), trace = 0)
fits$M4_bic_step <- step_fit
f$M4_bic_step <- formula(step_fit)

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
# Back-transform log forecasts to counts: lognormal mean exp(mu + s^2/2).
to_count <- function(mu, sigma) exp(mu + sigma^2 / 2)
metrics <- function(actual, pred) {
  e <- actual - pred
  c(MAE = mean(abs(e)), RMSE = sqrt(mean(e^2)), MAPE = 100 * mean(abs(e / actual)))
}
# Variance inflation factors computed from the design matrix (no car package).
# Month dummies are excluded from the report; trend is kept.
vif_table <- function(fit) {
  X <- model.matrix(fit)[, -1, drop = FALSE]
  X <- X[, !grepl("^month_f", colnames(X)), drop = FALSE]
  if (ncol(X) < 2) return(data.frame(term = colnames(X), VIF = 1))
  v <- vapply(seq_len(ncol(X)), function(j)
    1 / (1 - summary(lm(X[, j] ~ X[, -j]))$r.squared), numeric(1))
  data.frame(term = colnames(X), VIF = round(v, 2))
}
# Breusch-Pagan (studentized, Koenker) test on the model regressors.
bp_test <- function(fit) {
  e2 <- residuals(fit)^2
  X <- model.matrix(fit)[, -1, drop = FALSE]
  aux <- lm(e2 ~ X)
  stat <- length(e2) * summary(aux)$r.squared
  c(statistic = stat, df = ncol(X), p.value = pchisq(stat, ncol(X), lower.tail = FALSE))
}
# Breusch-Godfrey test for residual autocorrelation up to order p.
bg_test <- function(fit, p = 12) {
  e <- residuals(fit)
  X <- model.matrix(fit)
  E <- sapply(seq_len(p), function(k) c(rep(0, k), head(e, -k)))
  aux <- lm(e ~ X + E - 1)
  stat <- length(e) * summary(aux)$r.squared
  c(statistic = stat, df = p, p.value = pchisq(stat, p, lower.tail = FALSE))
}
dw_stat <- function(fit) { e <- residuals(fit); sum(diff(e)^2) / sum(e^2) }
# Newey-West HAC covariance (Bartlett kernel).
newey_west <- function(fit, L = floor(4 * (nobs(fit) / 100)^(2 / 9))) {
  X <- model.matrix(fit); e <- residuals(fit); n <- nrow(X)
  u <- X * e
  S <- crossprod(u)
  for (l in seq_len(L)) {
    G <- crossprod(u[-(1:l), , drop = FALSE], u[1:(n - l), , drop = FALSE])
    S <- S + (1 - l / (L + 1)) * (G + t(G))
  }
  B <- solve(crossprod(X))
  B %*% S %*% B * n / (n - ncol(X))
}
save_plot <- function(filename, draw, width = 1400, height = 850) {
  png(file.path(out, filename), width = width, height = height, res = 130)
  on.exit(dev.off(), add = TRUE)
  draw()
}

# ---------------------------------------------------------------------------
# 3. Candidate comparison on the common training observations
# ---------------------------------------------------------------------------
# Rolling-origin one-step-ahead validation inside the training period:
# the last 36 training months are forecast one at a time with an expanding
# window. This, not the holdout, is used to choose the model.
rolling_one_step <- function(formula, data, n_eval) {
  idx <- (nrow(data) - n_eval + 1):nrow(data)
  pred <- vapply(idx, function(i) {
    fit <- lm(formula, data = data[seq_len(i - 1), ])
    to_count(predict(fit, newdata = data[i, ]), summary(fit)$sigma)
  }, numeric(1))
  list(month = data$month[idx], actual = exp(data$log_y[idx]), pred = pred)
}
cv_n <- 36L
comparison <- do.call(rbind, lapply(names(fits), function(nm) {
  fit <- fits[[nm]]; s <- summary(fit)
  cv <- rolling_one_step(f[[nm]], train, cv_n)
  m <- metrics(cv$actual, cv$pred)
  data.frame(model = nm, k = length(coef(fit)) - 1, n = nobs(fit),
             R2 = s$r.squared, adj_R2 = s$adj.r.squared, sigma = s$sigma,
             AIC = AIC(fit), BIC = BIC(fit),
             cv_MAE = m[["MAE"]], cv_RMSE = m[["RMSE"]], cv_MAPE = m[["MAPE"]])
}))
comparison[-1] <- lapply(comparison[-1], function(x) round(x, 4))
write.csv(comparison, file.path(out, "01_model_comparison_train.csv"), row.names = FALSE)
print(comparison, row.names = FALSE)

# Nested F-tests: does each block of predictors add explanatory power?
nested <- anova(fits$M0_trend_season, fits$M1_expectations, fits$M2_macro, fits$M3_dynamic)
nested_df <- data.frame(model = names(fits)[1:4], as.data.frame(nested), check.names = FALSE)
write.csv(nested_df, file.path(out, "02_nested_F_tests.csv"), row.names = FALSE)

# Primary selection metric (agreed before looking at the holdout): rolling
# one-step RMSE on training data. Ties within 1% go to the smaller model.
best_rmse <- min(comparison$cv_RMSE)
cand <- comparison[comparison$cv_RMSE <= best_rmse * 1.01, ]
chosen <- cand$model[which.min(cand$k)]
note("Selected model (training rolling-origin RMSE): ", chosen)
final <- fits[[chosen]]
final_formula <- f[[chosen]]

# ---------------------------------------------------------------------------
# 4. Inference for the selected model
# ---------------------------------------------------------------------------
s <- summary(final)
ci <- confint(final, level = 0.95)
nw_se <- sqrt(diag(newey_west(final)))
coef_tab <- data.frame(term = rownames(s$coefficients), s$coefficients,
                       ci_low = ci[, 1], ci_high = ci[, 2],
                       NW_se = nw_se, NW_t = coef(final) / nw_se,
                       NW_p = 2 * pt(-abs(coef(final) / nw_se), df.residual(final)),
                       pct_effect = 100 * (exp(coef(final)) - 1),
                       check.names = FALSE, row.names = NULL)
names(coef_tab)[2:5] <- c("estimate", "std_error", "t_value", "p_value")
write.csv(coef_tab, file.path(out, "03_coefficients_selected.csv"), row.names = FALSE)
fstat <- s$fstatistic
note("Overall F-test: F(", fstat[2], ", ", fstat[3], ") = ", round(fstat[1], 2),
     ", p = ", signif(pf(fstat[1], fstat[2], fstat[3], lower.tail = FALSE), 3))
note("R2 = ", round(s$r.squared, 4), "; adjusted R2 = ", round(s$adj.r.squared, 4))
# Joint test of the monthly seasonal dummies.
no_season <- update(final, . ~ . - month_f)
season_F <- anova(no_season, final)
note("Joint F-test of month dummies: F = ", round(season_F$F[2], 2),
     ", p = ", signif(season_F$`Pr(>F)`[2], 3))
cat("\n"); print(s)

# The research question is about expectations, so also keep the full model's
# coefficients (with HAC SEs) even if selection drops those indicators.
full_tab <- local({
  fm <- fits$M3_dynamic; se <- sqrt(diag(newey_west(fm)))
  data.frame(term = names(coef(fm)), estimate = coef(fm),
             std_error = sqrt(diag(vcov(fm))), p_value = summary(fm)$coefficients[, 4],
             NW_se = se, NW_p = 2 * pt(-abs(coef(fm) / se), df.residual(fm)),
             row.names = NULL)
})
write.csv(full_tab, file.path(out, "03b_coefficients_M3_full.csv"), row.names = FALSE)

# ---------------------------------------------------------------------------
# 5. Multicollinearity
# ---------------------------------------------------------------------------
vif_all <- do.call(rbind, lapply(names(fits)[-1], function(nm)
  cbind(model = nm, vif_table(fits[[nm]]))))
write.csv(vif_all, file.path(out, "04_vif.csv"), row.names = FALSE)
note("Max VIF in selected model: ", max(vif_table(final)$VIF))

# ---------------------------------------------------------------------------
# 6. Residual diagnostics; level vs log response
# ---------------------------------------------------------------------------
# Same predictors with the untransformed count as response (lags of y in levels).
level_formula <- update(final_formula, companies_founded ~ .)
if (any(grepl("log_y_l", all.vars(final_formula)))) {
  level_formula <- update(level_formula, . ~ . - log_y_l1 - log_y_l12 + y_l1 + y_l12)
}
level_fit <- lm(level_formula, data = train)
diag_row <- function(nm, fit) {
  bp <- bp_test(fit); bg <- bg_test(fit, 12)
  sw <- shapiro.test(residuals(fit))
  data.frame(model = nm, n = nobs(fit),
             BP_stat = bp[["statistic"]], BP_p = bp[["p.value"]],
             BG12_stat = bg[["statistic"]], BG12_p = bg[["p.value"]],
             DW = dw_stat(fit), SW_W = unname(sw$statistic), SW_p = sw$p.value)
}
diagnostics <- rbind(diag_row("selected_level_response", level_fit),
                     diag_row(paste0(chosen, "_log_response"), final),
                     do.call(rbind, lapply(setdiff(names(fits), chosen),
                                           function(nm) diag_row(nm, fits[[nm]]))))
diagnostics[-1] <- lapply(diagnostics[-1], function(x) signif(x, 4))
write.csv(diagnostics, file.path(out, "05_residual_diagnostics.csv"), row.names = FALSE)
print(diagnostics, row.names = FALSE)

r <- residuals(final)
save_plot("01_residual_diagnostics.png", function() {
  par(mfrow = c(2, 2))
  plot(final, which = c(1, 2, 3, 5), col = "#245B83", pch = 16, cex = .6)
}, width = 1500, height = 1300)
save_plot("02_residuals_over_time.png", function() {
  par(mfrow = c(2, 1), mar = c(4, 4, 2.5, 1))
  plot(train$month, r, type = "h", col = "#245B83", xlab = "Month",
       ylab = "Residual (log)", main = paste("Residuals over time -", chosen))
  abline(h = 0, col = "grey40")
  acf(r, lag.max = 24, main = "Residual ACF")
}, width = 1400, height = 1100)
save_plot("03_level_vs_log_residuals.png", function() {
  par(mfrow = c(1, 2))
  plot(fitted(level_fit), residuals(level_fit), pch = 16, cex = .6, col = "#A23D3D",
       xlab = "Fitted", ylab = "Residual", main = "Level response")
  abline(h = 0, lty = 2)
  plot(fitted(final), r, pch = 16, cex = .6, col = "#245B83",
       xlab = "Fitted (log)", ylab = "Residual (log)", main = "Log response")
  abline(h = 0, lty = 2)
}, width = 1500, height = 700)

# ---------------------------------------------------------------------------
# 7. Outliers and influence (flag; never delete automatically)
# ---------------------------------------------------------------------------
n <- nobs(final); p <- length(coef(final))
infl <- data.frame(month = format(train$month, "%Y-%m"),
                   companies_founded = exp(train$log_y),
                   rstudent = rstudent(final), leverage = hatvalues(final),
                   cooks_d = cooks.distance(final),
                   dffits = dffits(final))
infl$flag_rstudent <- abs(infl$rstudent) > 3
infl$flag_leverage <- infl$leverage > 2 * p / n
infl$flag_cooks <- infl$cooks_d > 4 / n
flagged <- infl[infl$flag_rstudent | infl$flag_cooks, ]
write.csv(flagged, file.path(out, "06_influence_flags.csv"), row.names = FALSE)
note("Influence flags: |rstudent|>3: ", sum(infl$flag_rstudent),
     "; Cook's D > 4/n: ", sum(infl$flag_cooks),
     "; leverage > 2p/n: ", sum(infl$flag_leverage))
# Sensitivity: refit without Cook's-D-flagged months; compare coefficients.
if (nrow(flagged) > 0) {
  robust_fit <- lm(final_formula, data = train[!(infl$flag_rstudent | infl$flag_cooks), ])
  sens <- data.frame(term = names(coef(final)), full = coef(final),
                     without_flagged = coef(robust_fit)[names(coef(final))], row.names = NULL)
  write.csv(sens, file.path(out, "07_influence_sensitivity.csv"), row.names = FALSE)
}
save_plot("04_cooks_distance.png", function() {
  plot(train$month, infl$cooks_d, type = "h", col = "#245B83", xlab = "Month",
       ylab = "Cook's distance", main = "Influence on the selected model")
  abline(h = 4 / n, col = "#A23D3D", lty = 2)
  big <- order(-infl$cooks_d)[1:5]
  text(train$month[big], infl$cooks_d[big], infl$month[big], pos = 3, cex = .7)
})

# ---------------------------------------------------------------------------
# 8. Count-data GLM: Poisson, overdispersion, negative binomial
# ---------------------------------------------------------------------------
glm_formula <- update(final_formula, companies_founded ~ .)
pois <- glm(glm_formula, family = poisson, data = train)
dispersion <- sum(residuals(pois, type = "pearson")^2) / df.residual(pois)
qpois <- glm(glm_formula, family = quasipoisson, data = train)
nb <- MASS::glm.nb(glm_formula, data = train)
note("Poisson Pearson dispersion = ", round(dispersion, 1),
     " (1 expected under Poisson) -> ",
     ifelse(dispersion > 1.5, "strong overdispersion; Poisson SEs invalid", "no clear overdispersion"))
note("Negative binomial theta = ", round(nb$theta, 1), " (SE ", round(nb$SE.theta, 1), ")")
glm_tab <- data.frame(model = c("poisson", "quasipoisson", "neg_binomial"),
                      dispersion = c(dispersion, summary(qpois)$dispersion, NA),
                      theta = c(NA, NA, nb$theta),
                      AIC = c(AIC(pois), NA, AIC(nb)),
                      cv_RMSE = NA)
cv_nb <- local({
  idx <- (nrow(train) - cv_n + 1):nrow(train)
  pred <- vapply(idx, function(i) {
    fit <- MASS::glm.nb(glm_formula, data = train[seq_len(i - 1), ])
    predict(fit, newdata = train[i, ], type = "response")
  }, numeric(1))
  metrics(train$companies_founded[idx], pred)
})
glm_tab$cv_RMSE[3] <- cv_nb[["RMSE"]]
write.csv(glm_tab, file.path(out, "08_glm_comparison.csv"), row.names = FALSE)
nb_coef <- data.frame(term = names(coef(nb)), summary(nb)$coefficients,
                      pct_effect = 100 * (exp(coef(nb)) - 1),
                      check.names = FALSE, row.names = NULL)
write.csv(nb_coef, file.path(out, "09_negbin_coefficients.csv"), row.names = FALSE)

# ---------------------------------------------------------------------------
# 9. Holdout: one-step-ahead forecasts with 95% prediction intervals
# ---------------------------------------------------------------------------
# Each test month t is forecast with a model re-estimated on all data up to
# t-1 (expanding window). Predictors are lagged, so every input is observable
# at the forecast origin: no realized future X values are used.
all_obs <- d[usable, ]
holdout <- do.call(rbind, lapply(which(all_obs$month >= test_start), function(i) {
  past <- all_obs[seq_len(i - 1), ]
  fit <- lm(final_formula, data = past)
  pr <- predict(fit, newdata = all_obs[i, ], interval = "prediction", level = 0.95)
  nbf <- MASS::glm.nb(glm_formula, data = past)
  data.frame(month = format(all_obs$month[i], "%Y-%m"),
             actual = all_obs$companies_founded[i],
             lm_forecast = to_count(pr[1, "fit"], summary(fit)$sigma),
             lm_pi_low = exp(pr[1, "lwr"]), lm_pi_high = exp(pr[1, "upr"]),
             nb_forecast = predict(nbf, newdata = all_obs[i, ], type = "response"),
             seasonal_naive = exp(all_obs$log_y_l12[i]))
}))
holdout$inside_pi <- holdout$actual >= holdout$lm_pi_low & holdout$actual <= holdout$lm_pi_high
write.csv(holdout, file.path(out, "10_holdout_forecasts.csv"), row.names = FALSE)
holdout_metrics <- rbind(
  cbind(model = paste0("lm_log_", chosen), t(metrics(holdout$actual, holdout$lm_forecast))),
  cbind(model = "neg_binomial_same_predictors", t(metrics(holdout$actual, holdout$nb_forecast))),
  cbind(model = "seasonal_naive_benchmark", t(metrics(holdout$actual, holdout$seasonal_naive))))
holdout_metrics <- as.data.frame(holdout_metrics)
holdout_metrics[-1] <- lapply(holdout_metrics[-1], function(x) round(as.numeric(x), 2))
write.csv(holdout_metrics, file.path(out, "11_holdout_metrics.csv"), row.names = FALSE)
print(holdout_metrics, row.names = FALSE)
note("95% PI coverage on holdout: ", sum(holdout$inside_pi), "/12")

save_plot("05_holdout_forecasts.png", function() {
  hist_idx <- d$month >= as.Date("2022-01-01")
  rng <- range(c(d$companies_founded[hist_idx], holdout$lm_pi_low, holdout$lm_pi_high))
  hm <- as.Date(paste0(holdout$month, "-01"))
  plot(d$month[hist_idx], d$companies_founded[hist_idx], type = "l", lwd = 2,
       col = "grey30", ylim = rng, xlab = "Month", ylab = "New companies (count)",
       main = "One-step-ahead regression forecasts on the holdout (95% PI)")
  polygon(c(hm, rev(hm)), c(holdout$lm_pi_low, rev(holdout$lm_pi_high)),
          col = adjustcolor("#82AEC9", .4), border = NA)
  lines(hm, holdout$lm_forecast, col = "#245B83", lwd = 2, type = "b", pch = 16)
  abline(v = test_start, lty = 2, col = "#A23D3D")
  legend("topleft", c("Actual", "Regression forecast", "95% prediction interval"),
         col = c("grey30", "#245B83", "#82AEC9"), lwd = c(2, 2, 8), bty = "n")
})

# New observation: forecast for 2026-11 (first month after the data).
# All predictors are lagged, so they are known from data up to 2026-10.
nxt <- d[nrow(d), ]
nxt$month <- as.Date("2026-11-01")
nxt$trend <- d$trend[nrow(d)] + 1 / 12
nxt$month_f <- factor("Nov", levels = month.abb)
nxt$log_y_l1 <- d$log_y[nrow(d)]
nxt$log_y_l12 <- d$log_y[nrow(d) - 11]
nxt$econ_conf_l1 <- d$economic_confidence[nrow(d)]
nxt$cons_conf_l1 <- d$consumer_confidence[nrow(d)]
nxt$inflation_l1 <- d$inflation_yoy[nrow(d)]
nxt$policy_rate_l1 <- d$policy_rate[nrow(d)]
nxt$log_closed_l1 <- log(d$companies_closed[nrow(d)])
nxt$ip_yoy_l2 <- ip_yoy[nrow(d) - 1]
nxt$unemp_l2 <- d$unemployment_rate_sa[nrow(d) - 1]
full_fit <- lm(final_formula, data = all_obs)
pr_next <- predict(full_fit, newdata = nxt, interval = "prediction", level = 0.95)
ci_next <- predict(full_fit, newdata = nxt, interval = "confidence", level = 0.95)
new_obs <- data.frame(month = "2026-11",
                      forecast = to_count(pr_next[1, "fit"], summary(full_fit)$sigma),
                      mean_ci_low = exp(ci_next[1, "lwr"]), mean_ci_high = exp(ci_next[1, "upr"]),
                      pi_low = exp(pr_next[1, "lwr"]), pi_high = exp(pr_next[1, "upr"]))
write.csv(new_obs, file.path(out, "12_new_observation_forecast.csv"), row.names = FALSE)
note("Forecast for 2026-11: ", round(new_obs$forecast), " (95% PI ",
     round(new_obs$pi_low), "-", round(new_obs$pi_high), ")")

# ---------------------------------------------------------------------------
# 10. Sensitivity: 2014+ sample with real-sector and financing indicators
# ---------------------------------------------------------------------------
sens_formula <- update(final_formula, . ~ . + real_conf_l1 + loan_rate_l1 + cap_util_l1)
sens_cols <- unique(c(all.vars(sens_formula)))
sens_train <- d[complete.cases(d[sens_cols]) & d$month < test_start, ]
base_same <- lm(final_formula, data = sens_train)
sens_fit <- lm(sens_formula, data = sens_train)
sens_F <- anova(base_same, sens_fit)
sens_tab <- data.frame(sample = paste(format(min(sens_train$month), "%Y-%m"),
                                      format(max(sens_train$month), "%Y-%m")),
                       n = nrow(sens_train),
                       adj_R2_selected = summary(base_same)$adj.r.squared,
                       adj_R2_extended = summary(sens_fit)$adj.r.squared,
                       BIC_selected = BIC(base_same), BIC_extended = BIC(sens_fit),
                       F_added = sens_F$F[2], F_p = sens_F$`Pr(>F)`[2])
write.csv(sens_tab, file.path(out, "13_sensitivity_2014_extended.csv"), row.names = FALSE)
note("2014+ extended predictors: F = ", round(sens_F$F[2], 2), ", p = ",
     signif(sens_F$`Pr(>F)`[2], 3), " (n = ", nrow(sens_train), ")")

writeLines(c(
  "REGRESSION NOTES (generated by R/02_regression.R)",
  log_lines,
  "Response: log(companies_founded); count forecasts use exp(mu + sigma^2/2).",
  "Predictors are lagged by their assumed publication delay (1 or 2 months).",
  "commercial_credit_volume excluded (29 months only).",
  "Model chosen on training rolling-origin RMSE (last 36 training months); holdout used only for final evaluation.",
  "Inference uses OLS and Newey-West HAC standard errors because residual autocorrelation is tested.",
  "Flagged influential months were kept; section 7 reports a sensitivity refit without them."
), file.path(out, "00_regression_notes.txt"))
cat("\nREGRESSION COMPLETE. Outputs:", normalizePath(out), "\n")
