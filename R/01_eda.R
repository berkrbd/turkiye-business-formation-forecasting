# IE310 - Exploratory Data Analysis (Resul)
# Run from the repository root: source("R/01_eda.R")
# Base R only; no packages to install.
# The final 12 months are reserved for forecast evaluation.

input <- "data/processed/master_dataset.csv"
if (!file.exists(input)) stop("Open the GitHub project root in RStudio first.")
d <- read.csv(input, fileEncoding = "UTF-8-BOM",
              na.strings = c("", "NA"), check.names = FALSE)
d$month <- as.Date(paste0(d$month, "-01"))
expected <- seq(as.Date("2010-01-01"), as.Date("2026-10-01"), by = "month")
stopifnot(nrow(d) == 202L, identical(d$month, expected),
          !anyNA(d$companies_founded), all(d$companies_founded >= 0),
          all(d$companies_founded == floor(d$companies_founded)))
variables <- setdiff(names(d), "month")
stopifnot(all(vapply(d[variables], is.numeric, logical(1))))

# Holdout is fixed by date, not by model performance.
test_start <- as.Date("2025-11-01")
train <- d[d$month < test_start, ]
test <- d[d$month >= test_start, ]
stopifnot(nrow(train) == 190L, nrow(test) == 12L)
out <- "results/eda"
dir.create(out, recursive = TRUE, showWarnings = FALSE)

# Full-sample coverage only: retain all dates and do not impute.
coverage <- do.call(rbind, lapply(variables, function(v) {
  ok <- !is.na(d[[v]])
  data.frame(variable = v, observed = sum(ok), missing = sum(!ok),
    coverage_pct = round(100 * mean(ok), 2),
    first = if (any(ok)) format(min(d$month[ok]), "%Y-%m") else NA_character_,
    last = if (any(ok)) format(max(d$month[ok]), "%Y-%m") else NA_character_)
}))
write.csv(coverage, file.path(out, "01_coverage.csv"), row.names = FALSE)

# Descriptive statistics on training observations only.
desc <- do.call(rbind, lapply(variables, function(v) {
  x <- train[[v]]
  x <- x[is.finite(x)]
  n <- length(x)
  data.frame(variable = v, n = n, missing = nrow(train) - n,
    mean = if(n) mean(x) else NA_real_,
    median = if(n) median(x) else NA_real_,
    sd = if(n > 1) sd(x) else NA_real_,
    min = if(n) min(x) else NA_real_,
    q1 = if(n) unname(quantile(x, .25)) else NA_real_,
    q3 = if(n) unname(quantile(x, .75)) else NA_real_,
    max = if(n) max(x) else NA_real_)
}))
write.csv(desc, file.path(out, "02_descriptive_statistics_train.csv"), row.names = FALSE)

y <- train$companies_founded
month_group <- factor(format(train$month, "%m"), levels = sprintf("%02d", 1:12), labels = month.abb)
season <- do.call(rbind, lapply(month.abb, function(m) {
  x <- y[month_group == m]
  data.frame(month = m, n = length(x), mean = mean(x), median = median(x), sd = sd(x))
}))
write.csv(season, file.path(out, "03_monthly_seasonality_train.csv"), row.names = FALSE)

# Screening for unusual values; flag, never automatically delete.
q <- quantile(y, c(.25,.75), names = FALSE)
iq <- diff(q)
flag <- y < q[1] - 1.5*iq | y > q[2] + 1.5*iq
write.csv(data.frame(month = train$month[flag], companies_founded = y[flag]),
          file.path(out, "04_iqr_flags_train.csv"), row.names = FALSE)

# Pairwise correlations are descriptive only. Report sample size for each pair.
# Raw levels can share trends/seasonality; no causal or model-selection claim.
m <- as.matrix(train[variables])
corr <- suppressWarnings(cor(m, use = "pairwise.complete.obs"))
pair_n <- crossprod(1L * !is.na(m))
dimnames(pair_n) <- dimnames(corr)
write.csv(corr, file.path(out, "05_correlation_train.csv"))
write.csv(pair_n, file.path(out, "06_correlation_pair_counts_train.csv"))

# Save report-ready plots.
save_plot <- function(filename, draw, width = 1400, height = 850) {
  png(file.path(out, filename), width = width, height = height, res = 130)
  on.exit(dev.off(), add = TRUE)
  draw()
}

save_plot("01_company_formation_trend.png", function() {
  plot(train$month, y, type = "l", lwd = 2, col = "#245B83",
       xlab = "Month", ylab = "New companies (count)",
       main = "Monthly company formations - training sample")
  grid()
})

save_plot("02_company_formation_distribution.png", function() {
  hist(y, breaks = "FD", col = "#82AEC9", border = "white",
       main = "Distribution of monthly company formations", xlab = "New companies (count)")
  abline(v = mean(y), col = "#A23D3D", lwd = 2, lty = 2)
})

save_plot("03_company_formation_seasonality.png", function() {
  boxplot(y ~ month_group, col = "#D6E6F0", outline = TRUE,
          xlab = "Calendar month", ylab = "New companies (count)",
          main = "Company formations by calendar month")
})

save_plot("04_data_coverage.png", function() {
  par(mar = c(5, 17, 4, 2))
  o <- order(coverage$observed)
  barplot(coverage$coverage_pct[o], names.arg = coverage$variable[o],
          horiz = TRUE, las = 1, xlim = c(0,100), cex.names = .75,
          col = "#527FA0", xlab = "Available months (%)", main = "Data availability: 2010-2026")
}, width = 1500, height = 1100)

# A compact set of candidate series for visual exploration, not final predictors.
show <- c("companies_founded", "companies_closed", "economic_confidence",
          "consumer_confidence", "industrial_production", "inflation_yoy",
          "unemployment_rate_sa", "commercial_loan_interest", "usd_try_buying",
          "real_sector_confidence", "capacity_utilization", "policy_rate")
save_plot("05_candidate_series.png", function() {
  par(mfrow = c(4, 3), mar = c(3, 3, 2.5, 1), mgp = c(1.7, .5, 0))
  for (v in show) {
    plot(train$month, train[[v]], type = "l", col = "#245B83",
         main = gsub("_", " ", v), xlab = "", ylab = "", cex.main = .85)
  }
}, width = 1800, height = 1400)

# Screen a compact, common-date subset for the heatmap; keep other series in CSV.
heat <- setdiff(show, "companies_closed")
common <- train[complete.cases(train[heat]), heat, drop = FALSE]
if (nrow(common) > 2L) {
  heat_corr <- cor(common)
  save_plot("06_correlation_heatmap.png", function() {
    par(mar = c(12, 12, 4, 2))
    p <- ncol(heat_corr)
    image(seq_len(p), seq_len(p), heat_corr, zlim = c(-1,1),
          col = colorRampPalette(c("#B34B4B", "#FFFFFF", "#245B83"))(101),
          axes = FALSE, xlab = "", ylab = "",
          main = paste("Training correlations; common months =", nrow(common)))
    axis(1, at = seq_len(p), labels = gsub("_", " ", colnames(heat_corr)), las = 2, cex.axis = .72)
    axis(2, at = seq_len(p), labels = gsub("_", " ", rownames(heat_corr)), las = 2, cex.axis = .72)
    for (i in seq_len(p)) for (j in seq_len(p))
      text(i, j, sprintf("%.2f", heat_corr[i,j]), cex = .65)
    box()
  }, width = 1500, height = 1300)
}

writeLines(c(
  paste("Training:", min(train$month), "to", max(train$month), "|", nrow(train), "months"),
  paste("Holdout:", min(test$month), "to", max(test$month), "|", nrow(test), "months"),
  "The holdout is not used for descriptive statistics, correlation or outlier screening.",
  "Raw data were not changed; missing observations and flagged values were retained.",
  "Correlation does not establish causality. Trending levels can create spurious correlation.",
  "Verify release timing before using predictors; no regression or forecasting models fitted."
), file.path(out, "00_eda_notes.txt"))
cat("\nEDA COMPLETE\n")
cat("Dataset:", nrow(d), "months;", length(variables), "numeric variables\n")
cat("Training:", nrow(train), "| Holdout:", nrow(test), "\n")
print(desc[desc$variable == "companies_founded", ], row.names = FALSE)
cat("IQR flags:", sum(flag), "(not deleted)\n")
cat("Outputs:", normalizePath(out), "\n")
