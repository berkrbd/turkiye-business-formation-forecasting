# Can Economic Expectations Predict Business Formation in Türkiye?

**IE 310 — Forecasting Methods and Applications | 2026–2027 Fall**  
Gebze Technical University — Department of Industrial Engineering

*Working report, updated 20 December 2026. Sections 1–3 reflect the collected data and executed R EDA. Section 5 includes a preliminary time-series evaluation; final R output verification, the regression section and the joint model comparison remain pending.*

## 1. Introduction

Business formation is an observable indicator of entrepreneurial activity and changes in the business environment. In Türkiye, firms operate under changing financing costs, inflation, exchange rates and economic expectations. Forecasting monthly company registrations may therefore help institutions anticipate changes in business activity and plan their services. However, a company registration is not necessarily an innovative startup, an active enterprise or a successful venture.

This study investigates whether economic indicators, particularly confidence measures and financing conditions, provide useful information for predicting monthly company formations in Türkiye. Two complementary approaches are planned: multiple linear regression using economic indicators and univariate time series forecasting using the history of company formations. Their forecast accuracy will be evaluated over a common chronological holdout, where the required predictor information is available.

The main research question is: **Can economic expectations improve the prediction of monthly company formations relative to forecasts based on historical company formation patterns?** The study focuses on predictive relationships rather than causal effects.

## 2. Data and methodology

### 2.1 Data sources and variable definitions

The dataset combines official monthly company statistics from the Union of Chambers and Commodity Exchanges of Türkiye (TOBB), economic indicators from the Turkish Statistical Institute (TURKSTAT), and financial and real-sector indicators from the Central Bank of the Republic of Türkiye (CBRT/EVDS).

The dependent variable, `companies_founded`, is the national monthly count of newly registered companies from TOBB's province-level total. Cooperatives are excluded from this count and retained separately. The dataset also includes company closures and liquidations. Economic predictors are candidates, not a predetermined final model.

| Variable group | Candidate measures | Source |
| --- | --- | --- |
| Business activity | Company formations, closures, liquidations; separate cooperative counts | TOBB |
| Economic expectations | Economic, consumer, real-sector, services, retail and construction confidence | TURKSTAT / CBRT |
| Economic activity | Industrial production, capacity utilization, unemployment | TURKSTAT / CBRT |
| Prices and financial conditions | CPI, monthly and annual inflation, USD/TRY, policy and commercial lending rates, commercial credit stock | TURKSTAT / CBRT |

### 2.2 Data preparation and quality

The master dataset covers January 2010 to October 2026, comprising 202 consecutive monthly observations and 24 numerical variables (including the response and alternative indicator definitions). Python was used to collect and reshape the raw Excel and CSV files, while R was used for exploratory analysis and will be used for all statistical modeling.

TOBB counts were extracted from national totals in the province tables and checked against the corresponding summary tables. One discrepancy was observed in April 2011: 1,044 company closures in the province table versus 1,045 in the overview. The province total was retained consistently; the company formation response was unaffected. TURKSTAT series were filtered by geography, frequency, indicator definition, base year and seasonal adjustment as appropriate. Monthly and annual inflation rates were calculated from CPI. Commercial lending rates and USD/TRY were retrieved as monthly averages, policy rate changes were expanded by effective date and averaged over days in each month, and commercial credit stock was represented by the last available weekly observation in each month.

The observations were aligned by month. No missing data were imputed and no months were removed from the master dataset. Alternative seasonally adjusted series were retained separately. Detailed source definitions, aggregation rules and coverage are provided in the processed data dictionary and quality report.

| Coverage group | Available months | First month |
| --- | ---: | --- |
| Company formations and closures; economic and consumer confidence; CPI, inflation, industrial production and unemployment | 202 | 2010-01 |
| Policy rate | 197 | 2010-06 |
| Services, retail and construction confidence | 190 | 2011-01 |
| Real-sector confidence, commercial lending rate, USD/TRY and capacity utilization (including adjusted alternatives) | 154 | 2014-01 |
| Commercial credit stock | 29 | 2024-06 |

![Figure 1. Data availability across candidate variables.](../results/eda/04_data_coverage.png)

Commercial credit stock has substantially shorter coverage. Including it in a model together with the full dataset would restrict a complete-case sample to at most 29 months before lagging, including only 17 training observations. Its inclusion must therefore be justified separately rather than shrinking every analysis to its coverage. Exact metadata and publication timing for the financial series should be confirmed before modeling. The data are retrospective published series, not a reconstructed real-time vintage archive.

### 2.3 Evaluation design

The final 12 months are reserved for forecast evaluation, without random shuffling.

| Period | Dates | Months |
| --- | --- | ---: |
| Training | January 2010–October 2025 | 190 |
| Holdout | November 2025–October 2026 | 12 |

The univariate time series has complete coverage. Regression models may use a shorter training period depending on the selected predictors and lags. Comparisons between candidate regression models should use the same observations. Predictor selection, model order selection, transformations and diagnostics used for tuning should be performed on training data only.

Forecast comparisons should use the same forecast origins, horizon and target definition. Lagged predictors must be observable at the forecast origin, accounting for publication delays. Forecasts using realized contemporaneous predictors should be labeled conditional rather than treated as genuine out-of-sample forecasts. MAE and RMSE will be reported, with MAPE when appropriate. A primary selection metric and forecasting protocol must be agreed before evaluating holdout outcomes.

## 3. Exploratory data analysis

The exploratory statistics below use only the 190 training months. Full-sample coverage was checked separately. The reproducible Base R script is `R/01_eda.R`; the tables and figures are saved in `results/eda/`.

### 3.1 Descriptive statistics and distribution

| Statistic | Monthly company formations |
| --- | ---: |
| Observations | 190 |
| Missing observations | 0 |
| Mean | 6,888.64 |
| Median | 6,255 |
| Standard deviation | 2,817.44 |
| Minimum | 2,339 |
| First quartile | 4,600 |
| Third quartile | 9,333.5 |
| Maximum | 15,034 |

![Figure 2. Distribution of monthly company formations in the training sample.](../results/eda/02_company_formation_distribution.png)

The distribution shows considerable dispersion, with the mean exceeding the median, suggesting right skewness. The 1.5-IQR rule did not flag any observations. This does not rule out unusual movements relative to the series' local trend or seasonality. No observations were deleted, and the distribution of the response alone does not establish whether linear regression residuals satisfy their assumptions.

### 3.2 Trend and seasonality

![Figure 3. Monthly company formations, January 2010–October 2025.](../results/eda/01_company_formation_trend.png)

The training series displays changing levels and considerable variation. Following a low period around 2012–2013, company formations generally increased, with a sharp temporary decline around 2020 and a pronounced rise through 2022–2023. The series subsequently declined from its peak and continued to fluctuate. The visible trend and changing level suggest that stationarity should not be assumed.

![Figure 4. Company formations grouped by calendar month.](../results/eda/03_company_formation_seasonality.png)

January has the highest average formation count (8,290.69), while May has the lowest (6,164.63), a difference of approximately 34.5% relative to May. This suggests a calendar-month pattern. Because the series changes over time, these raw monthly comparisons are exploratory; seasonal dependence should be confirmed using decomposition and ACF/PACF analysis rather than treating the raw averages as proof of seasonality.

### 3.3 Relationships with economic indicators

Selected pairwise Pearson correlations with company formations in the training sample are shown below. The number of paired observations is reported because coverage differs between predictors.

| Candidate predictor | Correlation | Paired months |
| --- | ---: | ---: |
| Industrial production | 0.864 | 190 |
| Annual inflation | 0.743 | 190 |
| Consumer confidence | -0.729 | 190 |
| USD/TRY | 0.585 | 142 |
| Company closures | 0.536 | 190 |
| Policy rate | 0.494 | 185 |
| Commercial lending rate | 0.370 | 142 |
| Economic confidence | -0.355 | 190 |
| Unemployment rate | 0.108 | 190 |
| Real-sector confidence | 0.074 | 142 |
| Capacity utilization | 0.043 | 142 |

![Figure 5. Correlation matrix for selected variables over their common training period.](../results/eda/06_correlation_heatmap.png)

Industrial production and annual inflation show strong positive raw associations, while consumer confidence shows a strong negative raw association. Real-sector confidence and capacity utilization have weak contemporaneous linear correlations with the response. These results are descriptive and cannot establish economic causation or predictive performance. Common trends, seasonal effects, overlapping confidence measures and differences in coverage may distort the relationships. Lagged or transformed indicators may behave differently.

## 4. Multiple linear regression — pending

Report the regression specification, coefficient estimates, t-tests, F-test, confidence intervals, R-squared and adjusted R-squared; compare candidate models on common training observations and assess VIF. Discuss residual linearity, variance, normality, temporal dependence and influential observations. Assess the suitability of a count GLM and overdispersion. Include forecasts with appropriate intervals and clearly state how predictor values are obtained.

## 5. Time series analysis

### 5.1 Identification and evaluation design

The response is the monthly count of newly registered companies. The analysis uses 190 training observations from January 2010 through October 2025. November 2025 through October 2026 (12 observations) is kept as a chronological holdout. All forecasts are made from the same origin, October 2025, so the reported comparison evaluates a fixed 12-step-ahead horizon.

The training-series ACF declines slowly, while the series also shows a strong annual pattern around lag 12. This is consistent with changing level and seasonality; the level series should not be treated as stationary without differencing. The additive decomposition separates the evolving trend, recurring calendar-month pattern and remainder. ACF/PACF and decomposition figures are generated by \`R/03_time_series.R\`.

### 5.2 Forecasting models

The following models are compared on the same holdout: naive, drift, seasonal naive, Holt linear trend, additive and multiplicative Holt–Winters, and a small predeclared seasonal ARIMA candidate set. The seasonal ARIMA candidate is selected by AICc using training data only. The final 12 observations are not used to identify its order or estimate its parameters.

For the one-step seasonal naive benchmark, each month is forecast using the observed value from the same calendar month in the preceding year. The SARIMA model applies one regular and one annual seasonal difference; its MA and seasonal MA terms capture short-term and annual dependence.

### 5.3 Holdout forecast accuracy

An independent numerical cross-check of this protocol produced the following approximate metrics. The reproducible Base R script writes the definitive project outputs to \`results/timeseries/\`; rerun it before submission so the table can be reconciled with the exact R implementation.

| Model | RMSE | MAE | MAPE (%) |
| --- | ---: | ---: | ---: |
| SARIMA(0,1,1)(0,1,1)[12] | 1,241 | 919 | 9.33 |
| Holt–Winters additive | 1,248 | 993 | 10.08 |
| Seasonal naive | 1,289 | 814 | 8.44 |
| Holt–Winters multiplicative | 1,305 | 979 | 9.92 |
| Holt linear | 1,362 | 1,127 | 11.74 |
| Naive | 1,502 | 1,324 | 14.25 |
| Drift | 1,649 | 1,463 | 15.84 |

Seasonal naive performs best on all three metrics in this holdout. It also has a clear interpretation: each month is forecast from the same month in the previous year. SARIMA is the strongest fitted model, but it does not beat this baseline. Holt’s linear and both Holt–Winters forecasts perform poorly here. The multiplicative Holt–Winters model produces negative forecasts for some months, which are not meaningful for a company count. Results are specific to this 12-month period and should not be interpreted as a general guarantee of future accuracy.

### 5.4 Residual diagnostics and limitations

The selected SARIMA residuals are checked with residual plots, residual ACF, the Ljung–Box test at lags 12 and 24, and a Shapiro–Wilk test. The executed R output gives Ljung–Box p-values of 0.014 at lag 12 and 0.000032 at lag 24, rejecting the no-autocorrelation null at both lags. The Shapiro–Wilk p-value is 0.00000037, so residual normality is also not supported. The selected SARIMA therefore leaves temporal structure unexplained and should not be treated as a fully adequate error model. The seasonal-naive model remains the preferred benchmark because it has the lowest holdout error on each reported metric.

The seasonal decomposition is additive and descriptive; its seasonal pattern is assumed stable across years. The holdout contains only one annual cycle. The model comparison is consequently useful as a course-level evaluation, but further rolling-origin validation would be needed for a more stable performance estimate.

### 5.5 Reproducibility

Run \`source("R/03_time_series.R")\` from the repository root in RStudio. The script uses Base R and writes the training ACF/PACF, decomposition, candidate AICc values, 12-month forecasts, holdout metrics, forecast comparison plot and SARIMA residual diagnostics to \`results/timeseries/\`. It checks that the monthly dataset has 202 consecutive observations and that the train/holdout split is exactly 190/12.

## 6. Forecast comparison, discussion and conclusion

The executed time-series comparison shows that seasonal naive outperforms every candidate on RMSE, MAE and MAPE for this holdout. SARIMA is the best of the fitted models, but it has significant residual autocorrelation. Holt and Holt–Winters performed poorly in this run, and multiplicative Holt–Winters produced invalid negative forecasts for some months.

The project’s main research question—whether economic expectations improve forecasts relative to historical company-formation patterns—cannot be answered from the time-series models alone. It requires the regression forecast to be evaluated on the same target, origin, horizon and holdout, with predictor availability at each forecast origin checked. The regression work is in a separate open pull request; after it is reviewed and merged, compare its holdout metrics with these benchmarks before writing the final conclusion. Findings are predictive associations, not causal effects.

## Data references and reproducibility

- TOBB, Established and Liquidated Company Statistics. Original workbook URLs are listed in `data/raw/tobb/download_manifest.csv`.
- TURKSTAT, Data Portal: economic and consumer confidence, CPI, industrial production, sectoral confidence and labor force statistics. https://data.tuik.gov.tr/
- CBRT, Electronic Data Delivery System (EVDS): real-sector confidence, commercial lending rates, exchange rates, capacity utilization and commercial credit stock. https://evds2.tcmb.gov.tr/
- CBRT, policy rate history. Raw series: `data/raw/tcmb/policy_rate.csv`; exact source metadata to be finalized.
- Project data documentation: `data/processed/data_dictionary.csv`, `data/processed/data_quality_report.csv` and `docs/DATA_DICTIONARY.md`.

**Reproduce EDA from the repository root:** `source("R/01_eda.R")`. Data acquisition and preparation scripts are in `scripts/`. Final report must include model code and its verified outputs.
