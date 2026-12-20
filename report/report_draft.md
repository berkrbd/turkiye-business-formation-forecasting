# Can Economic Expectations Predict Business Formation in Türkiye?

**IE 310 — Forecasting Methods and Applications | 2026–2027 Fall**  
Gebze Technical University — Department of Industrial Engineering

*Working report, updated 20 December 2026. Sections 1–3 reflect the collected data and executed R EDA. Section 5 contains verified Base R time-series results; the regression section and joint model comparison remain pending.*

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

## 4. Multiple linear regression

The regression part is reproduced by `R/02_regression.R` (Base R only). The tables and figures are saved in `results/regression/`.

### 4.1 Specification

The response is the natural logarithm of monthly company formations. Section 4.3 explains why the log is used. Each predictor enters with a lag equal to its approximate publication delay, so a value is only used if it would have been published by the middle of the month being predicted:

- **One-month lag:** economic confidence, consumer confidence, annual CPI inflation, the policy rate and TOBB company closures (log).
- **Two-month lag:** annual industrial production growth and the seasonally adjusted unemployment rate.

Every candidate model also contains a linear time trend and eleven calendar-month dummies. These absorb the upward level shift and the seasonality documented in Section 3.2. Commercial credit stock is excluded because it covers only 29 months. Series that start in 2014 are not used, so the common sample can keep 2011–2013.

All candidate models are estimated on the same 176 training months, March 2011 to October 2025. The final 12 months, November 2025 to October 2026, never enter estimation or model selection. They are used only as new observations in Section 4.6.

### 4.2 Candidate models and model selection

Four nested candidates were estimated with `lm`. M3 is obtained from M2 by backward elimination: the predictor with the largest t-test p-value above 0.05 is removed and the model is re-estimated, until every remaining predictor is significant. The trend and month dummies are always retained.

| Model | Predictors added | k | R² | Adjusted R² | Max VIF |
| --- | --- | ---: | ---: | ---: | ---: |
| M0 | Trend + month dummies | 12 | 0.750 | 0.732 | 1.00 |
| M1 | + economic and consumer confidence | 14 | 0.765 | 0.745 | 2.75 |
| M2 | + inflation, policy rate, IP growth, unemployment, closures | 19 | 0.810 | 0.787 | 6.08 |
| M3 | M2 after backward elimination | 16 | 0.809 | 0.790 | 5.85 |

Partial F-tests compare each model with the previous one, using `anova(m1, m2)`. H0 is that all added coefficients are zero.

- **Confidence indices (M1 vs M0):** they improve the fit (F = 6.08, p = 0.003).
- **Macroeconomic block (M2 vs M1):** it improves the fit further (F = 7.35, p < 0.001).
- **Eliminated variables (M2 vs M3):** consumer confidence, industrial production growth and closures are jointly insignificant (F = 0.16, p = 0.92).

The selection rule was fixed in advance: choose the highest adjusted R² among the models whose VIFs are all below 10. M3 has the highest adjusted R² (0.790), and its largest VIF is 5.85 (trend), so multicollinearity is moderate. The two criteria therefore agree on M3.

### 4.3 Diagnostics and remedies

The diagnostic plots are saved as figures 01, 02 and 04:

- residuals vs fitted (linearity and constant variance)
- normal Q–Q plot (normality)
- scale–location plot (constant variance)
- residuals vs leverage (influence)

**Log transformation.** When the same model is fitted to the untransformed count, the residual spread grows with the fitted value (Figure 01, left). This indicates non-constant variance. The log response removes this funnel shape, and the residuals vs fitted plot shows no systematic curvature. The linear form is therefore adequate.

**Outliers and influence.** Studentized residuals (|r| > 3) and Cook's distance (> 4/n) were inspected. No observation was deleted. April 2020 has a studentized residual of −5.7, and April–May 2020 are the most influential months. They coincide with the COVID-19 curfews and business closures. A dummy variable for April–May 2020 was therefore added. The other flagged months mostly fall in religious-holiday months (for example August 2012, July 2016 and June 2019) and in the May 2021 full lockdown. Fixed calendar-month dummies cannot capture these moving holidays.

**Effect of the COVID dummy:**

- **Fit:** adjusted R² rises from 0.790 to 0.837. The dummy is highly significant (F = 58.4, p < 0.001).
- **Influence:** the largest Cook's distance falls from 0.34 to 0.09.
- **Residuals:** the Q–Q plot is much closer to the line.

After the dummy was added, backward elimination was repeated. Economic confidence, which was significant in M3 (p = 0.002), becomes insignificant (p = 0.89) and is removed. Its apparent explanatory power came almost entirely from the joint collapse of confidence and company formations in spring 2020.

### 4.4 Final model and inference

Final model: log(formations) = trend + month dummies + inflation(t−1) + policy rate(t−1) + unemployment(t−2) + COVID dummy. It is estimated on n = 176 months.

| Term | Estimate | Std. error | t | p | 95% CI | Effect on formations |
| --- | ---: | ---: | ---: | ---: | --- | --- |
| Trend (per year) | 0.0860 | 0.0073 | 11.78 | < 0.001 | [0.072, 0.100] | +9.0% per year |
| Inflation, t−1 (pp) | 0.0033 | 0.0010 | 3.16 | 0.002 | [0.001, 0.005] | +0.33% per pp |
| Policy rate, t−1 (pp) | −0.0077 | 0.0017 | −4.64 | < 0.001 | [−0.011, −0.004] | −0.76% per pp |
| Unemployment, t−2 (pp) | 0.0313 | 0.0102 | 3.05 | 0.003 | [0.011, 0.052] | +3.2% per pp |
| COVID (Apr–May 2020) | −0.9621 | 0.1259 | −7.64 | < 0.001 | [−1.211, −0.714] | −61.8% |

Because the response is logged, 100·(e^b − 1) is the percentage change in expected formations for a one-unit increase in a predictor, holding the others constant.

- **Policy rate:** a one-percentage-point higher policy rate is associated with about 0.8% fewer formations in the following month, consistent with tighter financing conditions.
- **Unemployment:** higher unemployment two months earlier is associated with more formations (about 3.2% per point). This is consistent with "necessity" entrepreneurship.
- **Inflation:** has a small positive association.
- **t-tests and CIs:** each t-test rejects H0: β = 0 at the 5% level, and no 95% confidence interval contains zero.
- **Overall F-test:** F(16, 159) = 57.2, p < 0.001, so it rejects H0 that all slope coefficients are zero.
- **Seasonality:** the month dummies are jointly significant (F = 4.10, p < 0.001).
- **Fit:** R² = 0.852 and adjusted R² = 0.837. The model explains about 84% of the variation in log formations, a large part of it through the trend and seasonality.

These are associations in observational data, not causal effects.

**Expectation indicators.** In the model that keeps all indicators (M2, `07_coefficients_M2_all_indicators.csv`), consumer confidence is insignificant (p = 0.91). After the COVID months are controlled for, economic confidence is also insignificant. The lagged confidence indices therefore add no explanatory power beyond financing conditions, inflation, labour-market conditions, trend and seasonality.

### 4.5 Generalized linear model

Company formations are non-negative counts, so a Poisson GLM with a log link and the same predictors was fitted with `glm(..., family = poisson)`. Its coefficients are almost identical to the log-linear model and have the same percentage interpretation. For example, the policy rate effect is −0.78% per point.

The Poisson model assumes that the variance equals the mean. The residual deviance is 26,942 on 159 degrees of freedom, a ratio of 169, far above 1. The data are therefore strongly overdispersed. Under the Poisson assumption the standard errors are much too small, and every coefficient has p ≈ 0.

A quasi-Poisson model (`family = quasipoisson`) keeps the same coefficients but estimates a dispersion parameter (165) and multiplies the standard errors by √165 ≈ 12.9. The table `08_poisson_vs_quasipoisson.csv` shows both side by side. With the corrected standard errors all retained predictors remain significant (quasi-Poisson p ≤ 0.001), but the p-values are now realistic. The count GLM leads to the same conclusions as the log-linear regression. Because the monthly counts are large (2,300–15,000), the log-linear model is an adequate approximation.

### 4.6 Predictions for new observations

The final model, estimated on the training months only, was used to predict the 12 months from November 2025 to October 2026 (`10_new_observation_forecasts.csv`, Figure 06). All predictor values are lagged, so they are known when each prediction is made. Predictions are converted back from the log scale with exp().

- **Confidence interval:** for the average formations in a month with those predictor values.
- **Prediction interval:** for a single month. It is wider because it also includes the month-to-month noise.

All 12 actual values lie inside their 95% prediction intervals. The model over-predicts in 9 of the 12 months. For example, for October 2026 it predicts 10,963 (PI 7,643–15,727) against an actual 9,056. This suggests the linear trend slightly overstates recent growth. Holdout error metrics and the comparison with the time series methods are reported in Section 6.

### 4.7 Limitations

- **Residual normality:** residuals are still not exactly normal (Shapiro–Wilk p < 0.001). The cause is the moving-holiday months.
- **Autocorrelation:** consecutive residuals are positively correlated (Durbin–Watson 1.33), as is common in monthly data. Standard errors may therefore be somewhat optimistic, and Part 2 models this dependence explicitly.
- **Publication lags:** lags are based on typical release calendars, not archived real-time vintages.
- **Additional checks:** numerical versions of the visual checks are in `13_additional_checks.csv` (Breusch–Pagan p = 0.40 after the COVID dummy, Shapiro–Wilk, Durbin–Watson and Breusch–Godfrey).

## 5. Time series analysis

### 5.1 Identification and evaluation design

The response is the monthly count of newly registered companies. The analysis uses 190 training observations from January 2010 through October 2025. November 2025 through October 2026 (12 observations) is kept as a chronological holdout. All forecasts use the same fixed origin, October 2025, and the same 12-month horizon.

The training-series ACF declines slowly and shows dependence around the annual lag. This indicates changing level and seasonality, so the level series should not be assumed stationary. The additive decomposition separates trend, recurring calendar-month pattern and remainder. ACF/PACF and decomposition figures are generated by `R/03_time_series.R`.

### 5.2 Forecasting models

The comparison includes naive, drift, seasonal naive, Holt linear trend, additive and multiplicative Holt–Winters, and a small predeclared seasonal ARIMA candidate set. The seasonal ARIMA candidate is selected by AICc on training data only; the final 12 observations are not used to select its order or estimate its parameters.

The seasonal naive benchmark forecasts each month from the same month in the previous year. For SARIMA, one regular and one annual seasonal difference are used, with moving-average terms for short-term and annual dependence.

### 5.3 Holdout forecast accuracy

The Base R script was run successfully in GitHub Actions on the project’s master dataset. The table reports its results for the fixed 190/12 split.

| Model | RMSE | MAE | MAPE (%) |
| --- | ---: | ---: | ---: |
| Seasonal naive | 1,289 | 814 | 8.44 |
| SARIMA(0,1,1)(0,1,1)[12] | 1,309 | 927 | 9.38 |
| Naive | 1,502 | 1,324 | 14.25 |
| Drift | 1,649 | 1,463 | 15.84 |
| Holt–Winters additive | 2,365 | 2,004 | 21.87 |
| Holt linear | 5,812 | 5,158 | 56.26 |
| Holt–Winters multiplicative | 9,020 | 8,051 | 84.50 |

Seasonal naive has the lowest RMSE, MAE and MAPE in this holdout. SARIMA is the strongest fitted model, but it does not outperform the seasonal-naive benchmark. The Holt and Holt–Winters results are substantially worse in this sample. Multiplicative Holt–Winters also produces negative forecasts in later holdout months; those forecasts are not meaningful for a count and that model is unsuitable for practical use here. Performance is specific to this 12-month period.

### 5.4 Residual diagnostics and limitations

The training-AICc-selected SARIMA is SARIMA(0,1,1)(0,1,1)[12]. Its Ljung–Box p-values are 0.014 at lag 12 and 0.000032 at lag 24, rejecting the no-autocorrelation null at both lags. The Shapiro–Wilk p-value is 0.00000037, so residual normality is also unsupported. The SARIMA leaves temporal structure unexplained and should not be treated as a fully adequate error model. The seasonal-naive model remains the preferred benchmark because it has the lowest holdout error on all three metrics.

The additive decomposition is descriptive and assumes a stable seasonal pattern. The holdout contains only one annual cycle, so rolling-origin validation would be needed for a more stable estimate of future accuracy.

### 5.5 Reproducibility

From the repository root, run `source("R/03_time_series.R")` in RStudio. The Base R script writes ACF/PACF and decomposition figures, candidate AICc values, forecasts, holdout metrics, a forecast comparison plot and SARIMA residual diagnostics to results/timeseries/. It checks that the monthly dataset contains 202 consecutive observations and that the split is exactly 190 training months and 12 holdout months.

## 6. Forecast comparison, discussion and conclusion

The executed time-series comparison shows that seasonal naive outperforms every candidate on RMSE, MAE and MAPE for this holdout. SARIMA is the best fitted model, but its residuals retain significant autocorrelation. Holt and Holt–Winters perform poorly in this run, and multiplicative Holt–Winters produces invalid negative forecasts in some months.

The project’s main research question—whether economic expectations improve forecasts relative to historical company-formation patterns—still requires comparing the regression forecast with these baselines using the same target, origin, horizon and holdout. Predictor availability at each forecast origin must also be checked. The regression work and this joint comparison remain separate project tasks. All results describe predictive performance, not causal effects.

## Data references and reproducibility

- TOBB, Established and Liquidated Company Statistics. Original workbook URLs are listed in `data/raw/tobb/download_manifest.csv`.
- TURKSTAT, Data Portal: economic and consumer confidence, CPI, industrial production, sectoral confidence and labor force statistics. https://data.tuik.gov.tr/
- CBRT, Electronic Data Delivery System (EVDS): real-sector confidence, commercial lending rates, exchange rates, capacity utilization and commercial credit stock. https://evds2.tcmb.gov.tr/
- CBRT, policy rate history. Raw series: `data/raw/tcmb/policy_rate.csv`; exact source metadata to be finalized.
- Project data documentation: `data/processed/data_dictionary.csv`, `data/processed/data_quality_report.csv` and `docs/DATA_DICTIONARY.md`.

**Reproduce EDA from the repository root:** `source("R/01_eda.R")`. Data acquisition and preparation scripts are in `scripts/`. Final report must include model code and its verified outputs.
