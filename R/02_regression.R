# IE310 - Coklu Dogrusal Regresyon (Eray)
# Proje kokunden calistir: source("R/02_regression.R")
# Sadece Base R; paket kurmaya gerek yok.
#
# Akis:
#   1) Degiskenler ve yayin gecikmeleri (lag)
#   2) Aday modeller (lm) ve t-testleriyle geriye dogru eleme
#   3) Model secimi: adjusted R2 + VIF; ic ice modeller icin F-testi (anova)
#   4) Diagnostik grafikler ve log donusumu gerekcesi
#   5) Aykiri / etkili gozlemler; cozum olarak COVID dummy'si
#   6) Nihai model: t-testleri, F-testi, guven araliklari, R2
#   7) GLM: Poisson ve quasi-Poisson (Y bir sayim degiskeni)
#   8) Yeni gozlemler icin tahmin: guven ve tahmin araliklari
#   9) Ek kontroller tablosu (isimli testler, sadece rapor eki icin)
# Son 12 ay (2025-11..2026-10) modele hic girmez; 8. bolumde "yeni gozlem" olarak
# tahmin edilir. Holdout hata karsilastirmasi (RMSE vb.) zaman serisi kismindadir.

input <- "data/processed/master_dataset.csv"
if (!file.exists(input)) stop("Once RStudio'da GitHub proje kokunu ac.")
d <- read.csv(input, fileEncoding = "UTF-8-BOM",
              na.strings = c("", "NA"), check.names = FALSE)
d$month <- as.Date(paste0(d$month, "-01"))
expected <- seq(as.Date("2010-01-01"), as.Date("2026-10-01"), by = "month")
stopifnot(nrow(d) == 202L, identical(d$month, expected), !anyNA(d$companies_founded))

out <- "results/regression"
dir.create(out, recursive = TRUE, showWarnings = FALSE)
unlink(list.files(out, full.names = TRUE))  # eski ciktilari temizle
test_start <- as.Date("2025-11-01")
log_lines <- character()
note <- function(...) {
  txt <- paste0(...)
  log_lines <<- c(log_lines, txt)
  cat(txt, "\n")
}
save_plot <- function(filename, draw, width = 1400, height = 850) {
  png(file.path(out, filename), width = width, height = height, res = 130)
  on.exit(dev.off(), add = TRUE)
  draw()
}

# ---------------------------------------------------------------------------
# 1. Degiskenler ve yayin gecikmeleri
# ---------------------------------------------------------------------------
# t ayinin kurulus sayisini t ayinin ortasinda (yaklasik 11'inde) tahmin
# ettigimizi varsayiyoruz ve sadece o tarihte yayinlanmis bilgiyi kullaniyoruz:
#   1 ay gecikmeli: TOBB sayilari, guven endeksleri, enflasyon, politika faizi
#   2 ay gecikmeli: sanayi uretimi ve issizlik (TUIK yaklasik 40 gun sonra yayinlar)
# Boylece "gelecekteki X degerlerini biliyormus gibi" tahmin yapmiyoruz.
# Yayin takvimleri TUIK/TCMB takvimleriyle ayrica teyit edilmeli.
# commercial_credit_volume kullanilmadi: sadece 29 ay veri var (2024-06..2026-10).
lagv <- function(x, k) c(rep(NA, k), head(x, -k))
y <- d$companies_founded
ip_yoy <- 100 * (d$industrial_production / lagv(d$industrial_production, 12) - 1)

d$log_y <- log(y)
d$trend <- seq_len(nrow(d)) / 12  # 2010-01'den beri gecen yil
d$month_f <- factor(format(d$month, "%m"), levels = sprintf("%02d", 1:12), labels = month.abb)
d$econ_conf_l1 <- lagv(d$economic_confidence, 1)
d$cons_conf_l1 <- lagv(d$consumer_confidence, 1)
d$inflation_l1 <- lagv(d$inflation_yoy, 1)
d$policy_rate_l1 <- lagv(d$policy_rate, 1)
d$log_closed_l1 <- lagv(log(d$companies_closed), 1)
d$ip_yoy_l2 <- lagv(ip_yoy, 2)
d$unemp_l2 <- lagv(d$unemployment_rate_sa, 2)
# COVID kapanma aylari (Nisan-Mayis 2020; sokaga cikma kisitlamalari, Haziran'da
# normallesme basladi): 5. bolumdeki etkili gozlem analizinde one cikan aylar.
# Bu iki ayda 1, digerlerinde 0.
d$covid <- as.integer(format(d$month, "%Y-%m") %in% c("2020-04", "2020-05"))

# ---------------------------------------------------------------------------
# 2. Aday modeller
# ---------------------------------------------------------------------------
# Bagimli degisken log(kurulus sayisi); gerekcesi 4. bolumde.
# Modeller adim adim buyuyor, boylece her blogun katkisini F-testiyle olcebiliyoruz.
# Trend ve ay dummy'leri, serideki artis egilimini ve mevsimselligi tasiyor;
# boylece ekonomik gostergelerin etkisi bunlarin uzerine olculuyor.
f <- list(
  M0_trend_season = log_y ~ trend + month_f,
  M1_expectations = log_y ~ trend + month_f + econ_conf_l1 + cons_conf_l1,
  M2_macro = log_y ~ trend + month_f + econ_conf_l1 + cons_conf_l1 +
    inflation_l1 + policy_rate_l1 + ip_yoy_l2 + unemp_l2 + log_closed_l1
)
# Eksik degerleri sadece kullandigimiz sutunlara bakarak eliyoruz; butun
# modeller ayni aylar uzerinde karsilastiriliyor.
needed <- unique(c(unlist(lapply(f, all.vars)), "covid"))
usable <- complete.cases(d[needed])
train <- d[usable & d$month < test_start, ]
test <- d[d$month >= test_start, ]
stopifnot(nrow(test) == 12L, all(complete.cases(test[needed])))
note("Ortak egitim orneklemi: ", format(min(train$month), "%Y-%m"), " - ",
     format(max(train$month), "%Y-%m"), " (", nrow(train), " ay)")
note("Holdout: ", format(min(test$month), "%Y-%m"), " - ",
     format(max(test$month), "%Y-%m"), " (12 ay, modele girmiyor)")
# Formulu cagrinin icine yazarak kuruyoruz ki update()/anova() sorunsuz calissin.
fit_lm <- function(fm) do.call("lm", list(formula = fm, data = quote(train)))
fits <- lapply(f, fit_lm)

# Geriye dogru eleme (t-testleriyle): M2'den basla, p-degeri 0.05'ten buyuk olan
# en anlamsiz degiskeni cikar, modeli yeniden kur; hepsi anlamli olana kadar devam et.
# Trend, ay dummy'leri (ve 5. bolumde COVID dummy'si) her zaman modelde kalir.
backward <- function(start) {
  dropped <- character()
  cur <- start
  repeat {
    co <- summary(fit_lm(cur))$coefficients
    cand <- co[!grepl("^\\(Intercept\\)$|^trend$|^month_f|^covid$", rownames(co)), , drop = FALSE]
    if (nrow(cand) == 0 || max(cand[, 4]) <= 0.05) break
    worst <- rownames(cand)[which.max(cand[, 4])]
    dropped <- c(dropped, sprintf("%s (p = %.3f)", worst, max(cand[, 4])))
    cur <- update(cur, paste(". ~ . -", worst))
  }
  list(formula = cur, dropped = dropped)
}
be <- backward(f$M2_macro)
f$M3_backward <- be$formula
fits$M3_backward <- fit_lm(be$formula)
drop_order <- be$dropped
note("Geriye eleme sirasi: ", paste(drop_order, collapse = ", "))

# ---------------------------------------------------------------------------
# 3. Model secimi: adjusted R2 + VIF
# ---------------------------------------------------------------------------
# VIF: bir degiskenin diger X'lerle ne kadar aciklanabildigini olcer.
# 10'un ustu ciddi coklu dogrusal baglanti (multicollinearity) demektir.
# Ay dummy'leri VIF tablosuna alinmadi.
vif_table <- function(fit) {
  X <- model.matrix(fit)[, -1, drop = FALSE]
  X <- X[, !grepl("^month_f", colnames(X)), drop = FALSE]
  if (ncol(X) < 2) return(data.frame(term = colnames(X), VIF = 1))
  v <- vapply(seq_len(ncol(X)), function(j)
    1 / (1 - summary(lm(X[, j] ~ X[, -j]))$r.squared), numeric(1))
  data.frame(term = colnames(X), VIF = round(v, 2))
}
comparison <- do.call(rbind, lapply(names(fits), function(nm) {
  fit <- fits[[nm]]; s <- summary(fit)
  data.frame(model = nm, predictors = length(coef(fit)) - 1, n = nobs(fit),
             R2 = round(s$r.squared, 4), adj_R2 = round(s$adj.r.squared, 4),
             max_VIF = max(vif_table(fit)$VIF))
}))
write.csv(comparison, file.path(out, "01_model_comparison.csv"), row.names = FALSE)
vif_all <- do.call(rbind, lapply(names(fits)[-1], function(nm)
  cbind(model = nm, vif_table(fits[[nm]]))))
write.csv(vif_all, file.path(out, "02_vif.csv"), row.names = FALSE)
print(comparison, row.names = FALSE)

# Ic ice modeller icin F-testi: "Eklenen degisken blogu modeli anlamli
# olcude iyilestirdi mi?" H0: eklenen katsayilarin hepsi 0.
nested <- as.data.frame(anova(fits$M0_trend_season, fits$M1_expectations, fits$M2_macro))
drop_F <- as.data.frame(anova(fits$M3_backward, fits$M2_macro))[2, ]
nested_df <- rbind(
  data.frame(comparison = c("M0", "M1 vs M0", "M2 vs M1"),
             added = c("-", "guven endeksleri", "makro gostergeler"),
             nested, check.names = FALSE),
  data.frame(comparison = "M2 vs M3", added = "elenen degiskenler birlikte",
             drop_F, check.names = FALSE))
write.csv(nested_df, file.path(out, "03_nested_F_tests.csv"), row.names = FALSE)
print(nested_df, row.names = FALSE)

# Secim kurali: VIF'i 10'un altinda kalan modeller arasinda adjusted R2'si en yuksek olan.
ok <- comparison$max_VIF < 10
chosen <- comparison$model[ok][which.max(comparison$adj_R2[ok])]
note("Secilen model (VIF < 10 icinde en yuksek adjusted R2): ", chosen)
selected <- fits[[chosen]]

# ---------------------------------------------------------------------------
# 4. Diagnostik grafikler; seviye mi log mu?
# ---------------------------------------------------------------------------
# Ayni degiskenlerle bagimli degiskeni log almadan kurup grafikleri karsilastiriyoruz.
level_fit <- fit_lm(update(f[[chosen]], companies_founded ~ .))
save_plot("01_level_vs_log_residuals.png", function() {
  par(mfrow = c(1, 2))
  plot(fitted(level_fit), residuals(level_fit), pch = 16, cex = .6, col = "#A23D3D",
       xlab = "Fitted", ylab = "Residual", main = "Level response")
  abline(h = 0, lty = 2)
  plot(fitted(selected), residuals(selected), pch = 16, cex = .6, col = "#245B83",
       xlab = "Fitted (log)", ylab = "Residual (log)", main = "Log response")
  abline(h = 0, lty = 2)
}, width = 1500, height = 700)
# Residuals vs fitted, Q-Q, scale-location, residuals vs leverage
save_plot("02_diagnostics_before_covid_dummy.png", function() {
  par(mfrow = c(2, 2))
  plot(selected, which = c(1, 2, 3, 5), col = "#245B83", pch = 16, cex = .6)
}, width = 1500, height = 1300)

# ---------------------------------------------------------------------------
# 5. Aykiri ve etkili gozlemler; cozum olarak COVID dummy'si
# ---------------------------------------------------------------------------
# |studentized residual| > 3: aykiri gozlem. Cook's D > 4/n: modeli tek basina
# etkileyen gozlem. Gozlemleri silmiyoruz; nedeni belli olan COVID kapanmasini
# bir dummy degiskenle modele ekliyoruz.
influence_tab <- function(fit) {
  n <- nobs(fit)
  data.frame(month = format(train$month, "%Y-%m"), companies_founded = train$companies_founded,
             rstudent = rstudent(fit), leverage = hatvalues(fit), cooks_d = cooks.distance(fit),
             flag_outlier = abs(rstudent(fit)) > 3, flag_cooks = cooks.distance(fit) > 4 / n)
}
infl0 <- influence_tab(selected)
write.csv(infl0[infl0$flag_outlier | infl0$flag_cooks, ],
          file.path(out, "04_influence_flags_before.csv"), row.names = FALSE)

# COVID dummy'si eklendikten sonra eleme tekrarlaniyor: bazi gostergelerin
# anlamliligi sadece COVID aylarindan geliyor olabilir.
covid_start <- update(f$M2_macro, . ~ . + covid)
be2 <- backward(covid_start)
note("COVID dummy'si ile tekrar eleme sirasi: ", paste(be2$dropped, collapse = ", "))
econ_p <- function(fm) summary(fit_lm(fm))$coefficients["econ_conf_l1", 4]
note("Ekonomik guven p-degeri (secilen model): COVID dummy'siz ", round(econ_p(f[[chosen]]), 3),
     ", COVID dummy'li ", round(econ_p(update(f[[chosen]], . ~ . + covid)), 3))
final_formula <- be2$formula
final <- fit_lm(final_formula)
cmp_final <- data.frame(model = c(chosen, "final_with_covid"),
                        adj_R2 = c(summary(selected)$adj.r.squared, summary(final)$adj.r.squared),
                        max_VIF = c(max(vif_table(selected)$VIF), max(vif_table(final)$VIF)),
                        shapiro_wilk_p = c(shapiro.test(residuals(selected))$p.value,
                                           shapiro.test(residuals(final))$p.value))
write.csv(cmp_final, file.path(out, "05b_before_after_covid.csv"), row.names = FALSE)
infl1 <- influence_tab(final)
write.csv(infl1[infl1$flag_outlier | infl1$flag_cooks, ],
          file.path(out, "05_influence_flags_after.csv"), row.names = FALSE)
covid_F <- anova(update(final, . ~ . - covid), final)
note("COVID dummy F-testi: F = ", round(covid_F$F[2], 2), ", p = ", signif(covid_F$`Pr(>F)`[2], 3),
     "; adjusted R2 ", round(summary(selected)$adj.r.squared, 4), " -> ",
     round(summary(final)$adj.r.squared, 4), "; max VIF ", max(vif_table(final)$VIF))
note("Aykiri (|rstudent|>3): ", sum(infl0$flag_outlier), " -> ", sum(infl1$flag_outlier),
     "; Cook's D > 4/n: ", sum(infl0$flag_cooks), " -> ", sum(infl1$flag_cooks),
     "; en buyuk Cook's D: ", round(max(infl0$cooks_d), 3), " -> ", round(max(infl1$cooks_d), 3))
save_plot("03_cooks_distance_before_after.png", function() {
  par(mfrow = c(2, 1), mar = c(4, 4, 2.5, 1))
  for (k in 1:2) {
    tab <- list(infl0, infl1)[[k]]
    plot(train$month, tab$cooks_d, type = "h", col = "#245B83", xlab = "Month",
         ylab = "Cook's distance", ylim = c(0, max(infl0$cooks_d) * 1.1),
         main = c("Before COVID dummy", "After COVID dummy")[k])
    abline(h = 4 / nrow(tab), col = "#A23D3D", lty = 2)
    big <- order(-tab$cooks_d)[1:3]
    text(train$month[big], tab$cooks_d[big], tab$month[big], pos = 3, cex = .7)
  }
}, width = 1400, height = 1100)
save_plot("04_diagnostics_final.png", function() {
  par(mfrow = c(2, 2))
  plot(final, which = c(1, 2, 3, 5), col = "#245B83", pch = 16, cex = .6)
}, width = 1500, height = 1300)
save_plot("05_residuals_over_time.png", function() {
  par(mfrow = c(2, 1), mar = c(4, 4, 2.5, 1))
  plot(train$month, residuals(final), type = "h", col = "#245B83", xlab = "Month",
       ylab = "Residual (log)", main = "Residuals over time - final model")
  abline(h = 0, col = "grey40")
  acf(residuals(final), lag.max = 24, main = "Residual ACF")
}, width = 1400, height = 1100)

# ---------------------------------------------------------------------------
# 6. Nihai model: t-testleri, F-testi, guven araliklari, R2
# ---------------------------------------------------------------------------
# t-testi: H0: katsayi = 0. F-testi: H0: butun egim katsayilari = 0.
# Y log oldugu icin 100*(exp(b)-1) = X bir birim artinca Y'deki yuzde degisim.
s <- summary(final)
ci <- confint(final, level = 0.95)
coef_tab <- data.frame(term = rownames(s$coefficients), estimate = s$coefficients[, 1],
                       std_error = s$coefficients[, 2], t_value = s$coefficients[, 3],
                       p_value = s$coefficients[, 4], ci_low = ci[, 1], ci_high = ci[, 2],
                       pct_effect = 100 * (exp(coef(final)) - 1),
                       pct_ci_low = 100 * (exp(ci[, 1]) - 1), pct_ci_high = 100 * (exp(ci[, 2]) - 1),
                       row.names = NULL)
write.csv(coef_tab, file.path(out, "06_coefficients_final.csv"), row.names = FALSE)
fstat <- s$fstatistic
note("Genel F-testi: F(", fstat[2], ", ", fstat[3], ") = ", round(fstat[1], 2),
     ", p = ", signif(pf(fstat[1], fstat[2], fstat[3], lower.tail = FALSE), 3))
note("R2 = ", round(s$r.squared, 4), "; adjusted R2 = ", round(s$adj.r.squared, 4))
season_F <- anova(update(final, . ~ . - month_f), final)
note("Ay dummy'leri birlikte F-testi: F = ", round(season_F$F[2], 2),
     ", p = ", signif(season_F$`Pr(>F)`[2], 3))
cat("\n"); print(s)
# Arastirma sorusu beklentilerle ilgili oldugu icin tum gostergeleri iceren
# modelin (M2) katsayilarini da sakliyoruz.
m3 <- summary(fits$M2_macro)$coefficients
m3_ci <- confint(fits$M2_macro)
write.csv(data.frame(term = rownames(m3), estimate = m3[, 1], std_error = m3[, 2],
                     t_value = m3[, 3], p_value = m3[, 4], ci_low = m3_ci[, 1],
                     ci_high = m3_ci[, 2], row.names = NULL),
          file.path(out, "07_coefficients_M2_all_indicators.csv"), row.names = FALSE)

# ---------------------------------------------------------------------------
# 7. GLM: Poisson ve quasi-Poisson
# ---------------------------------------------------------------------------
# Y aylik bir sayim (count) oldugu icin ayni degiskenlerle log baglantili Poisson
# GLM kuruyoruz. Katsayilar lm'deki gibi yorumlanir: 100*(exp(b)-1) = yuzde etki.
# Poisson varyansin ortalamaya esit oldugunu varsayar. Residual deviance /
# serbestlik derecesi 1'den cok buyukse overdispersion vardir: katsayilar yine
# gecerli ama Poisson standart hatalari cok kucuk, p-degerleri fazla iyimser kalir.
# Quasi-Poisson ayni modeli kurar, sadece varyansi bir dispersiyon parametresiyle
# buyutur; boylece standart hatalar ve p-degerleri gercekci hale gelir.
glm_formula <- update(final_formula, companies_founded ~ .)
pois <- glm(glm_formula, family = poisson, data = train)
qpois <- glm(glm_formula, family = quasipoisson, data = train)
dispersion <- summary(qpois)$dispersion  # Pearson ki-kare / serbestlik derecesi
note("Poisson: residual deviance / df = ", round(deviance(pois) / df.residual(pois), 1),
     "; quasi-Poisson dispersiyon parametresi = ", round(dispersion, 1),
     " (Poisson varsayiminda ~1 beklenir) -> overdispersion var")
# Poisson ve quasi-Poisson ayni katsayilari verir. Fark standart hatalarda:
# quasi-Poisson standart hatalari sqrt(dispersiyon) ile carpar
# (burada yaklasik sqrt(dispersiyon) kat daha genis), bu yuzden p-degerleri buyur.
ps <- summary(pois)$coefficients
qs <- summary(qpois)$coefficients
glm_cmp <- data.frame(term = rownames(ps), estimate = ps[, 1],
                      pct_effect = 100 * (exp(ps[, 1]) - 1),
                      poisson_se = ps[, 2], poisson_p = ps[, 4],
                      quasi_se = qs[, 2], quasi_p = qs[, 4],
                      se_ratio = qs[, 2] / ps[, 2],
                      lm_estimate = coef(final)[rownames(ps)], row.names = NULL)
write.csv(glm_cmp, file.path(out, "08_poisson_vs_quasipoisson.csv"), row.names = FALSE)
print(glm_cmp[!grepl("^month_f", glm_cmp$term), ], row.names = FALSE, digits = 3)
write.csv(data.frame(residual_deviance = deviance(pois), df = df.residual(pois),
                     deviance_ratio = deviance(pois) / df.residual(pois),
                     quasi_dispersion = dispersion, poisson_AIC = AIC(pois)),
          file.path(out, "09_glm_dispersion.csv"), row.names = FALSE)

# ---------------------------------------------------------------------------
# 8. Yeni gozlemler icin tahmin (2025-11..2026-10)
# ---------------------------------------------------------------------------
# Egitim verisiyle kurulan nihai model, modele hic girmemis son 12 ayi tahmin
# ediyor. X'ler gecikmeli oldugu icin hepsi tahmin aninda biliniyor.
# Guven araligi: ortalama kurulus sayisi icin. Tahmin araligi: tek bir ay icin
# (her zaman daha genis). Log olcekten sayiya exp() ile donuyoruz.
pr <- predict(final, newdata = test, interval = "prediction", level = 0.95)
cf <- predict(final, newdata = test, interval = "confidence", level = 0.95)
new_obs <- data.frame(month = format(test$month, "%Y-%m"), actual = test$companies_founded,
                      forecast = exp(pr[, "fit"]),
                      conf_int_low = exp(cf[, "lwr"]), conf_int_high = exp(cf[, "upr"]),
                      pred_int_low = exp(pr[, "lwr"]), pred_int_high = exp(pr[, "upr"]))
new_obs$inside_pred_int <- new_obs$actual >= new_obs$pred_int_low &
  new_obs$actual <= new_obs$pred_int_high
write.csv(new_obs, file.path(out, "10_new_observation_forecasts.csv"), row.names = FALSE)
print(new_obs, row.names = FALSE)
note("Yeni gozlemler: gercek degerlerin ", sum(new_obs$inside_pred_int),
     "/12'si %95 tahmin araliginda")

save_plot("06_new_observation_forecasts.png", function() {
  hist_idx <- d$month >= as.Date("2022-01-01")
  rng <- range(c(d$companies_founded[hist_idx], new_obs$pred_int_low, new_obs$pred_int_high))
  plot(d$month[hist_idx], d$companies_founded[hist_idx], type = "l", lwd = 2,
       col = "grey30", ylim = rng, xlab = "Month", ylab = "New companies (count)",
       main = "Regression predictions for new months (95% CI and PI)")
  polygon(c(test$month, rev(test$month)), c(new_obs$pred_int_low, rev(new_obs$pred_int_high)),
          col = adjustcolor("#82AEC9", .35), border = NA)
  polygon(c(test$month, rev(test$month)), c(new_obs$conf_int_low, rev(new_obs$conf_int_high)),
          col = adjustcolor("#245B83", .35), border = NA)
  lines(test$month, new_obs$forecast, col = "#245B83", lwd = 2, type = "o", pch = 16)
  abline(v = test_start, lty = 2, col = "#A23D3D")
  legend("topleft", c("Actual", "Prediction", "95% confidence interval", "95% prediction interval"),
         col = c("grey30", "#245B83", adjustcolor("#245B83", .5), "#82AEC9"),
         lwd = c(2, 2, 8, 8), bty = "n")
})

# ---------------------------------------------------------------------------
# 9. Ek kontroller (rapor ekine): grafiklerin sayisal karsiliklari
# ---------------------------------------------------------------------------
# Breusch-Pagan: residual varyansi sabit mi? (H0: sabit varyans)
# Shapiro-Wilk: residual'lar normal mi? (H0: normal)
# Durbin-Watson: ardisik aylarin hatalari iliskili mi? (~2 ise iliski yok)
# Breusch-Godfrey(12): 12 aya kadar hata otokorelasyonu var mi? (H0: yok)
bp_test <- function(fit) {
  X <- model.matrix(fit)[, -1, drop = FALSE]
  stat <- nobs(fit) * summary(lm(residuals(fit)^2 ~ X))$r.squared
  pchisq(stat, ncol(X), lower.tail = FALSE)
}
bg_test <- function(fit, p = 12) {
  e <- residuals(fit)
  E <- sapply(seq_len(p), function(k) c(rep(0, k), head(e, -k)))
  stat <- length(e) * summary(lm(e ~ model.matrix(fit) + E - 1))$r.squared
  pchisq(stat, p, lower.tail = FALSE)
}
checks <- do.call(rbind, lapply(list(level_response = level_fit, selected_log = selected,
                                     final_with_covid = final), function(fit) {
  e <- residuals(fit)
  data.frame(breusch_pagan_p = bp_test(fit), shapiro_wilk_p = shapiro.test(e)$p.value,
             durbin_watson = sum(diff(e)^2) / sum(e^2), breusch_godfrey12_p = bg_test(fit))
}))
checks <- cbind(model = rownames(checks), signif(checks, 3), row.names = NULL)
write.csv(checks, file.path(out, "13_additional_checks.csv"), row.names = FALSE)
print(checks, row.names = FALSE)

writeLines(c("REGRESYON NOTLARI (R/02_regression.R tarafindan uretildi)", log_lines,
  "Bagimli degisken: log(companies_founded). X'ler yayin gecikmesine gore 1-2 ay gecikmeli.",
  "commercial_credit_volume kullanilmadi (29 ay).",
  "Secim: VIF < 10 olan modeller icinde en yuksek adjusted R2; son 12 ay modele girmedi."),
  file.path(out, "00_regression_notes.txt"))
cat("\nREGRESYON TAMAM. Ciktilar:", normalizePath(out), "\n")
