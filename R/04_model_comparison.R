# IE310: supplementary comparison of economic expectations and historical forecasts.
# Run from the repository root: source("R/04_model_comparison.R")
# Base R only. Original regression and fixed-origin time-series results are unchanged.
d <- read.csv("data/processed/master_dataset.csv", fileEncoding="UTF-8-BOM",
              na.strings=c("", "NA"), check.names=FALSE)
d$month <- as.Date(paste0(d$month, "-01"))
stopifnot(identical(d$month, seq(as.Date("2010-01-01"), as.Date("2026-10-01"), by="month")),
          all(is.finite(d$companies_founded)), all(d$companies_founded > 0))
d$log_y <- log(d$companies_founded)
d$trend <- seq_len(nrow(d))/12
d$month_f <- factor(format(d$month, "%m"), levels=sprintf("%02d", 1:12), labels=month.abb)
d$covid <- as.integer(format(d$month,"%Y-%m") %in% c("2020-04","2020-05"))
lagv <- function(x,k) c(rep(NA_real_,k), head(x,-k))
test <- which(d$month >= as.Date("2025-11-01"))
first_train <- which(d$month == as.Date("2011-03-01"))
stopifnot(length(test)==12L, length(first_train)==1L)
out <- "results/comparison"
dir.create(out, recursive=TRUE, showWarnings=FALSE)

# A/B and C/D differ only by the two confidence indicators.
# Freeze the formulas; no backward elimination or holdout-driven tuning.
forms <- list(
  A_baseline = log_y ~ trend + month_f,
  B_expectations = log_y ~ trend + month_f + econ + consumer,
  C_macro = log_y ~ trend + month_f + inflation + policy + unemployment + covid,
  D_combined = log_y ~ trend + month_f + inflation + policy + unemployment + covid + econ + consumer
)
# Two explicitly distinct information sets:
# 1. Before target month starts: TOBB t-1 is not published yet, so latest
#    response is t-2 and SARIMA must forecast two observations ahead.
#    Conservative lagged X: confidence t-2, CPI t-2, rate t-1, labor t-3.
# 2. End of target month, before its TOBB release: t-1 is published;
#    one-step ahead in observation time, a calendar-month nowcast.
#    This preserves Eray's lag choices (confidence/CPI/rate t-1, labor t-2).
# These are release-aware approximations, not reconstructed data vintages.
# TOBB: https://tobb.org.tr/BilgiErisimMudurlugu/Sayfalar/uvyt.php
# TURKSTAT: https://takvim.tuik.gov.tr/
# The exact historical release dates and policy-rate metadata are not verified.
protocols <- list(
  pre_month = list(y_lag=2L, conf_lag=2L, cpi_lag=2L, rate_lag=1L, labor_lag=3L),
  month_end_nowcast = list(y_lag=1L, conf_lag=1L, cpi_lag=1L, rate_lag=1L, labor_lag=2L)
)
specs <- list(
  list(order=c(0,1,1), seasonal=c(0,1,1)),
  list(order=c(1,1,0), seasonal=c(0,1,1)),
  list(order=c(0,1,1), seasonal=c(1,1,0)),
  list(order=c(0,1,0), seasonal=c(0,1,1))
)
spec_name <- function(s) paste0("SARIMA(",paste(s$order,collapse=","),")(",
                               paste(s$seasonal,collapse=","),")[12]")
fit_arima <- function(y,s) {
  fit <- stats::arima(y, order=s$order, seasonal=list(order=s$seasonal,period=12),
                     include.mean=FALSE,method="ML")
  if (!is.null(fit$code) && fit$code != 0L) stop("SARIMA optimization did not converge")
  fit
}
aicc <- function(fit) {
  k <- length(coef(fit))+1L
  n <- nobs(fit)
  AIC(fit)+2*k*(k+1)/(n-k-1)
}
preds <- list()
order_log <- list()
for (protocol in names(protocols)) {
  p <- protocols[[protocol]]
  x <- d
  x$econ <- lagv(x$economic_confidence,p$conf_lag)
  x$consumer <- lagv(x$consumer_confidence,p$conf_lag)
  x$inflation <- lagv(x$inflation_yoy,p$cpi_lag)
  x$policy <- lagv(x$policy_rate,p$rate_lag)
  x$unemployment <- lagv(x$unemployment_rate_sa,p$labor_lag)
  needed <- unique(unlist(lapply(forms,all.vars)))
  # Common training dates for all methods within each origin.
  initial_end <- test[1]-p$y_lag
  initial_rows <- seq.int(first_train,initial_end)
  stopifnot(all(complete.cases(x[initial_rows,needed])))
  initial_y <- ts(x$companies_founded[initial_rows],start=c(2011,3),frequency=12)
  ic <- vapply(specs,function(s) tryCatch(aicc(fit_arima(initial_y,s)),error=function(e) Inf),numeric(1))
  if (!any(is.finite(ic))) stop("No valid initial SARIMA fit")
  selected <- which.min(ic)
  order_log[[protocol]] <- data.frame(protocol=protocol,
      model=vapply(specs,spec_name,character(1)),initial_AICc=ic,
      selected=seq_along(specs)==selected,
      initial_train_end=format(x$month[initial_end],"%Y-%m"))
  for (i in test) {
    end <- i-p$y_lag
    rows <- seq.int(first_train,end)
    train <- x[rows,,drop=FALSE]
    new <- x[i,,drop=FALSE]
    # Do not allow missing X to silently change the comparison sample.
    stopifnot(all(complete.cases(train[needed])),all(complete.cases(new[needed])))
    # The observed target in new is never used by predict.lm.
    # exp(log forecast) matches the original regression point forecast
    # (geometric-mean estimate, not an arithmetic-mean bias correction).
    pred <- vapply(forms,function(f) {
      m <- lm(f,data=train)
      stopifnot(nobs(m)==nrow(train),!anyNA(coef(m)))
      as.numeric(exp(predict(m,newdata=new)))
    },numeric(1))
    y <- ts(train$companies_founded,start=c(2011,3),frequency=12)
    ar <- fit_arima(y,specs[[selected]])
    pred <- c(pred, Naive=tail(as.numeric(y),1),
              Seasonal_naive=x$companies_founded[i-12L],
              SARIMA=as.numeric(predict(ar,n.ahead=p$y_lag)$pred[p$y_lag]))
    issue_month <- if(protocol=="pre_month") i-1L else i
    issue_date <- x$month[issue_month+1L]-1
    if(issue_month==nrow(x)) issue_date <- seq(x$month[issue_month],by="month",length.out=2)[2]-1
    stopifnot(all(is.finite(pred)))
    preds[[length(preds)+1L]] <- data.frame(
      protocol=protocol, month=format(x$month[i],"%Y-%m"),
      issue_date=as.character(issue_date),
      train_end=format(x$month[end],"%Y-%m"), n_train=nrow(train),
      model=names(pred), actual=x$companies_founded[i],forecast=as.numeric(pred))
  }
}
forecasts <- do.call(rbind,preds)
forecasts$error <- forecasts$forecast-forecasts$actual
stopifnot(nrow(forecasts)==2L*12L*7L,
          !anyDuplicated(forecasts[c("protocol","month","model")]))
metrics <- do.call(rbind,lapply(split(forecasts,list(forecasts$protocol,forecasts$model),drop=TRUE),function(z){
  data.frame(protocol=z$protocol[1],model=z$model[1],n=nrow(z),
      RMSE=sqrt(mean(z$error^2)),MAE=mean(abs(z$error)),
      MAPE_pct=100*mean(abs(z$error/z$actual)),mean_error=mean(z$error))
}))
metrics <- metrics[order(match(metrics$protocol,names(protocols)),metrics$RMSE),]
row.names(metrics) <- NULL
stopifnot(all(metrics$n==12L))
# Positive improvement means adding confidence reduces the error.
effects <- do.call(rbind,lapply(names(protocols),function(p){
  m <- metrics[metrics$protocol==p,]
  do.call(rbind,lapply(list(c("A_baseline","B_expectations"),c("C_macro","D_combined")),function(pair){
    a <- m[m$model==pair[1],]; b <- m[m$model==pair[2],]
    data.frame(protocol=p,without_confidence=pair[1],with_confidence=pair[2],
               RMSE_without=a$RMSE,RMSE_with=b$RMSE,
               RMSE_improvement_pct=100*(a$RMSE-b$RMSE)/a$RMSE,
               MAE_improvement_pct=100*(a$MAE-b$MAE)/a$MAE,
               MAPE_improvement_pct=100*(a$MAPE_pct-b$MAPE_pct)/a$MAPE_pct)
  }))
}))
write.csv(forecasts,file.path(out,"01_rolling_forecasts.csv"),row.names=FALSE)
write.csv(metrics,file.path(out,"02_rolling_metrics.csv"),row.names=FALSE)
write.csv(effects,file.path(out,"03_expectations_increment.csv"),row.names=FALSE)
write.csv(do.call(rbind,order_log),file.path(out,"04_initial_sarima_orders.csv"),row.names=FALSE)

# Simple monochrome figure: errors for the primary pre-month evaluation.
png(file.path(out,"01_pre_month_rmse.png"),width=1400,height=800,res=140)
m <- metrics[metrics$protocol=="pre_month",]
par(mar=c(5,10,3,2))
barplot(rev(m$RMSE),names.arg=rev(m$model),horiz=TRUE,las=1,
        col="grey75",border="grey25",xlab="RMSE (companies)",
        main="Rolling forecasts issued before the target month")
dev.off()
png(file.path(out,"02_pre_month_forecasts.png"),width=1500,height=850,res=140)
z <- forecasts[forecasts$protocol=="pre_month",]
months <- unique(z$month)
plot(seq_along(months),z$actual[z$model=="A_baseline"],type="o",pch=16,
     ylim=range(c(z$actual,z$forecast)),xaxt="n",xlab="Target month",
     ylab="New companies",main="Pre-month forecasts and actual counts")
axis(1,at=seq_along(months),labels=months,las=2,cex.axis=.75)
sel <- c("C_macro","D_combined","Seasonal_naive","SARIMA")
for(j in seq_along(sel)) lines(seq_along(months),z$forecast[z$model==sel[j]],
    col="grey30",lty=j+1,lwd=1.7)
legend("topleft",c("Actual",sel),lty=1:5,col=c("black",rep("grey30",4)),bty="n",cex=.8)
dev.off()
writeLines(c(
  "Supplementary retrospective evaluation; model specifications were proposed after the original holdout results were seen.",
  "Both protocols use expanding training windows, a common start (2011-03), fixed regression formulas and an initial-training-only SARIMA order.",
  "Pre-month is the primary comparison: issue at end of t-1; TOBB through t-2; SARIMA horizon 2 in observation time; confidence/CPI lag 2, policy lag 1, labor lag 3.",
  "Month-end nowcast is a sensitivity check: issue at end of t; TOBB through t-1; SARIMA horizon 1; confidence/CPI/policy lag 1, labor lag 2.",
  "Release assumptions are approximate and retrospective data can contain revisions; this is not a real-time vintage backtest.",
  "Regression point forecasts use exp(log forecast), as in R/02_regression.R.",
  "Positive improvement in 03_expectations_increment.csv means smaller errors with confidence.",
  "RMSE is the primary metric; MAE and MAPE are secondary. A single reused holdout cannot establish general predictive superiority.",
  "Original fixed-origin time-series and original regression evaluations are retained separately."
),file.path(out,"00_comparison_notes.txt"))
cat("\nROLLING MODEL COMPARISON COMPLETE\n")
print(metrics,row.names=FALSE,digits=5)
cat("\nINCREMENTAL VALUE OF CONFIDENCE\n")
print(effects,row.names=FALSE,digits=5)
cat("\nOutputs:",normalizePath(out),"\n")
