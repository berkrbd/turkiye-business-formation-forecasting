# IE310 - Time Series Forecasting (Berk)
# Run from repository root: source("R/03_time_series.R")
# Base R only. Final 12 months held out and never used for fitting.
input <- "data/processed/master_dataset.csv"
if (!file.exists(input)) stop("Open the GitHub project root as the working directory.")
d <- read.csv(input, fileEncoding = "UTF-8-BOM", na.strings = c("", "NA"), check.names = FALSE)
d$month <- as.Date(paste0(d$month, "-01"))
expected <- seq(as.Date("2010-01-01"), as.Date("2026-10-01"), by = "month")
stopifnot(nrow(d) == 202L, identical(d$month, expected), !anyNA(d$companies_founded),
          all(d$companies_founded > 0))
test_start <- as.Date("2025-11-01")
train_rows <- d$month < test_start
test_rows <- d$month >= test_start
y_train <- as.numeric(d$companies_founded[train_rows])
y_test <- as.numeric(d$companies_founded[test_rows])
test_months <- d$month[test_rows]
h <- length(y_test)
stopifnot(length(y_train) == 190L, h == 12L)
out <- "results/timeseries"
dir.create(out, recursive = TRUE, showWarnings = FALSE)

# ACF/PACF and additive decomposition use training data only.
train_ts <- ts(y_train, start = c(2010, 1), frequency = 12)
png(file.path(out, "01_acf_pacf_train.png"), width = 1500, height = 700, res = 130)
par(mfrow = c(1, 2))
acf(train_ts, lag.max = 36, main = "Training series ACF")
pacf(train_ts, lag.max = 36, main = "Training series PACF")
dev.off()
decomp <- decompose(train_ts, type = "additive")
png(file.path(out, "02_additive_decomposition_train.png"), width = 1200, height = 900, res = 130)
plot(decomp)
dev.off()
write.csv(data.frame(month = d$month[train_rows], observed = y_train,
                     trend = as.numeric(decomp$trend),
                     seasonal = as.numeric(decomp$seasonal),
                     remainder = as.numeric(decomp$random)),
          file.path(out, "01_decomposition_components.csv"), row.names = FALSE)

# All forecasts use one fixed origin (October 2025), horizon 12 months.
forecasts <- list()
forecasts[["Naive"]] <- rep(tail(y_train, 1), h)
forecasts[["Seasonal naive"]] <- rep(tail(y_train, 12), length.out = h)
forecasts[["Drift"]] <- tail(y_train, 1) +
  seq_len(h) * (tail(y_train, 1) - y_train[1]) / (length(y_train) - 1)
holt_fit <- HoltWinters(train_ts, beta = TRUE, gamma = FALSE)
forecasts[["Holt linear"]] <- as.numeric(predict(holt_fit, n.ahead = h))
hw_add_fit <- HoltWinters(train_ts, beta = TRUE, gamma = TRUE, seasonal = "additive")
forecasts[["Holt-Winters additive"]] <- as.numeric(predict(hw_add_fit, n.ahead = h))
hw_mul_fit <- HoltWinters(train_ts, beta = TRUE, gamma = TRUE, seasonal = "multiplicative")
forecasts[["Holt-Winters multiplicative"]] <- as.numeric(predict(hw_mul_fit, n.ahead = h))

# Small, predeclared seasonal ARIMA candidate set; choose by training AICc.
candidates <- list(
  list(name = "SARIMA(0,1,1)(0,1,1)[12]", order = c(0, 1, 1), seasonal = c(0, 1, 1)),
  list(name = "SARIMA(1,1,0)(0,1,1)[12]", order = c(1, 1, 0), seasonal = c(0, 1, 1)),
  list(name = "SARIMA(0,1,1)(1,1,0)[12]", order = c(0, 1, 1), seasonal = c(1, 1, 0)),
  list(name = "SARIMA(0,1,0)(0,1,1)[12]", order = c(0, 1, 0), seasonal = c(0, 1, 1))
)
fits <- list()
aicc_values <- rep(NA_real_, length(candidates))
for (i in seq_along(candidates)) {
  spec <- candidates[[i]]
  fit <- tryCatch(stats::arima(train_ts, order = spec$order,
    seasonal = list(order = spec$seasonal, period = 12),
    include.mean = FALSE, method = "ML"), error = function(e) NULL)
  if (!is.null(fit)) {
    k <- length(stats::coef(fit)) + 1L
    n <- length(y_train)
    aicc_values[i] <- stats::AIC(fit) + 2 * k * (k + 1) / (n - k - 1)
    fits[[i]] <- fit
  }
}
if (all(!is.finite(aicc_values))) stop("All seasonal ARIMA candidates failed to fit.")
best_i <- which.min(aicc_values)
best_spec <- candidates[[best_i]]
best_fit <- fits[[best_i]]
sarima_pred <- stats::predict(best_fit, n.ahead = h)
forecasts[[best_spec$name]] <- as.numeric(sarima_pred$pred)
write.csv(data.frame(model = vapply(candidates, function(z) z$name, character(1)),
                     training_AICc = aicc_values),
          file.path(out, "02_sarima_candidate_aicc.csv"), row.names = FALSE)

# Holdout metrics: RMSE, MAE, MAPE and mean forecast error (forecast - actual).
metric_rows <- lapply(names(forecasts), function(nm) {
  err <- forecasts[[nm]] - y_test
  data.frame(model = nm, RMSE = sqrt(mean(err^2)), MAE = mean(abs(err)),
             MAPE_pct = mean(abs(err / y_test)) * 100, mean_error = mean(err))
})
metrics <- do.call(rbind, metric_rows)
metrics <- metrics[order(metrics$RMSE), ]
write.csv(metrics, file.path(out, "03_holdout_metrics.csv"), row.names = FALSE)
forecast_table <- data.frame(month = test_months, actual = y_test)
for (nm in names(forecasts)) forecast_table[[nm]] <- forecasts[[nm]]
write.csv(forecast_table, file.path(out, "04_holdout_forecasts.csv"), row.names = FALSE)

# Residual diagnostics for the training-AICc-selected SARIMA.
# Omit the first 24 observations to reduce diffuse seasonal-start effects.
res_all <- as.numeric(stats::residuals(best_fit))
res <- res_all[seq_len(length(res_all)) > 24]
df_model <- sum(best_spec$order[c(1, 3)]) + sum(best_spec$seasonal[c(1, 3)])
lb12 <- Box.test(res, lag = 12, type = "Ljung-Box", fitdf = df_model)
lb24 <- Box.test(res, lag = 24, type = "Ljung-Box", fitdf = df_model)
shapiro <- shapiro.test(res)
diagnostics <- data.frame(model = best_spec$name, residual_n = length(res),
  residual_mean = mean(res), residual_sd = sd(res),
  ljung_box_lag12_statistic = unname(lb12$statistic),
  ljung_box_lag12_p_value = lb12$p.value,
  ljung_box_lag24_statistic = unname(lb24$statistic),
  ljung_box_lag24_p_value = lb24$p.value,
  shapiro_w = unname(shapiro$statistic), shapiro_p_value = shapiro$p.value)
write.csv(diagnostics, file.path(out, "05_sarima_residual_diagnostics.csv"), row.names = FALSE)

png(file.path(out, "03_holdout_forecast_comparison.png"), width = 1500, height = 850, res = 130)
plot(d$month[train_rows], y_train, type = "l", xlim = range(d$month),
     ylim = range(c(y_train, y_test, unlist(forecasts))),
     xlab = "Month", ylab = "New companies",
     main = "12-month holdout forecasts (origin: October 2025)")
lines(test_months, y_test, col = "black", lwd = 2)
lines(test_months, forecasts[["Seasonal naive"]], col = "#2878B5", lwd = 2, lty = 2)
lines(test_months, forecasts[[best_spec$name]], col = "#C23B22", lwd = 2, lty = 3)
legend("topleft", legend = c("Training series", "Actual holdout", "Seasonal naive", best_spec$name),
       col = c("black", "black", "#2878B5", "#C23B22"), lty = c(1, 1, 2, 3),
       lwd = c(1, 2, 2, 2), bty = "n")
dev.off()
png(file.path(out, "04_selected_sarima_residual_checks.png"), width = 1500, height = 700, res = 130)
par(mfrow = c(1, 2))
plot(res, type = "l", xlab = "Residual index", ylab = "Residual",
     main = paste(best_spec$name, "training residuals"))
abline(h = 0, col = "red", lty = 2)
acf(res, lag.max = 36, main = "Selected SARIMA residual ACF")
dev.off()
cat("Training period: 2010-01 to 2025-10 (190 months)\n")
cat("Holdout period: 2025-11 to 2026-10 (12 months)\n")
cat("Selected on training AICc:", best_spec$name, "\n")
cat("Outputs written to", out, "\n")
print(metrics, row.names = FALSE)
print(diagnostics, row.names = FALSE)
