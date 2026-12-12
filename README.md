# Türkiye Business Formation Forecasting

IE310 — Forecasting Methods and Applications | Group term project

**Research question:** Can economic expectations predict business formation in Türkiye?

The target is monthly registered company formations (TOBB), not technology startup creation or venture success. The initial candidate predictor pool covers company closures, confidence indices, financing conditions, industrial production, inflation, exchange rates and labor market indicators. Final predictors and sample dates will be selected after data quality assessment.

## Repository structure

- `scripts/`: data acquisition utilities
- `data/raw/`: original data downloads (local only)
- `data/processed/`: cleaned monthly datasets (local only initially)
- `R/`: reproducible data preparation and statistical analysis
- `results/`: generated tables and plots (local only initially)
- `report/`: report and presentation materials

## Data acquisition

Run from the repository root with Python 3:

```bash
python scripts/tobb_indir.py
```

The script downloads Excel links from the official TOBB archive into `data/raw/tobb/`, writes a download log, and creates `data/raw/TOBB_raw.zip`. Live download has not yet been validated; verify the log and date coverage before using the data. Raw files and credentials are excluded from Git.

## Analysis roadmap

1. Acquire TOBB and macroeconomic data; document sources, units, frequencies, release lags and monthly aggregation rules.
2. Assess data quality, join by month and establish chronological training/test periods.
3. Multiple linear regression: inference, adjusted R², VIF, residual and influence diagnostics, GLM suitability, prediction intervals.
4. Time series: ACF/PACF, decomposition/differencing, naive and seasonal naive where applicable, Holt–Winters, ARIMA/SARIMA, RMSE/MAE/MAPE, residual diagnostics and Ljung–Box.
5. Compare forecasts on a common holdout, respecting predictor availability; interpret business implications and limitations.
6. Prepare reproducible R code, report and presentation in accordance with the course rubric.

No model has been fitted and no empirical conclusions have been reached yet.
