# Angle effect in the diffusion model, by testing format, age band and dataset; and reliability on the corrected basis.
#   Rscript --vanilla diffirt/08_diffirt_strata.R      (writes models/diffirt_strata.rds)
# The Q-diffusion model is refit within each stratum of persons (same item-class constraints as the preferred fit).
# Item difficulty v rises with rotation angle; the "angle effect" is the slope of log v on angle (per 40 degrees),
# estimated by GLS from the class-level log v and their covariance (from the Hessian), separately for 2D and 3D,
# over the angles both stimulus types share (40-120 degrees; 2D over all angles as a secondary summary).
# Because each stratum's theta is normalised to median 1, class levels are not comparable across strata but the
# slope of log v on angle is. The likelihood conditions on the responses actually observed, so adaptive item
# selection (which depends on earlier responses) is ignorable for these item parameters.
suppressMessages({library(dplyr); library(tidyr); library(readr); library(purrr); library(here)})
.libPaths(c(path.expand("~/Library/R/diffirt-fast"), .libPaths()))
suppressMessages(library(diffIRT))

m <- read_rds(here("data/diffirt_mats_rtmin0.5.rds"))
runs <- m$runs; cls_all <- m$cols$item_uid

# The likelihood is a product over trials, so how trials are laid out in columns does not matter as long as parameters are
# shared within item class. diffIRT needs a starting value for any column with accuracy below .5, which happens by chance
# for sparse columns in small strata, so trials are re-laid into columns = item class x occurrence within the run
# (about 60 columns, each with many observations) instead of the 81 stimulus x occurrence columns.
relayout <- function(rt, x) {
  ij <- which(!is.na(rt), arr.ind = TRUE)
  d <- tibble(p = ij[, 1], cls = cls_all[ij[, 2]], rt = rt[ij], x = x[ij]) |>
    mutate(occ = row_number(), .by = c(p, cls), colname = paste(cls, occ, sep = "|"))
  cols <- sort(unique(d$colname)); id <- match(d$colname, cols)
  R <- X <- matrix(NA_real_, nrow(rt), length(cols)); R[cbind(d$p, id)] <- d$rt; X[cbind(d$p, id)] <- d$x
  list(rt = R, x = X, cls = sub("\\|.*", "", cols))
}

# Columns with few observations are dropped (a rule that depends only on how many trials a column has, not on the
# responses in it). The threshold starts at 60 and is raised only if the fit fails. diffIRT >= 1.6.0 starts a column
# below chance from the other columns of its class, so 60 now works for every stratum that can be fitted; earlier versions
# stopped at such columns, which raised the threshold to 100 for uniandes-co-rural and left two strata without a fit.
fit_stratum <- function(rows, label, min_ns = c(60, 100, 150, 250)) {
  lay <- relayout(m$rt[rows, , drop = FALSE], m$x[rows, , drop = FALSE])
  for (min_n in min_ns) {
    r <- fit_stratum1(lay, label, min_n)
    if (!is.null(r)) return(r)
  }
  NULL
}
fit_stratum1 <- function(lay, label, min_n) {
  rt <- lay$rt; x <- lay$x; cls <- lay$cls
  used <- colSums(!is.na(rt)) >= min_n
  if (sum(used) < 12 || n_distinct(cls[used]) < 6) return(NULL)
  rt <- rt[, used, drop = FALSE]; x <- x[, used, drop = FALSE]; cls <- cls[used]
  keep <- rowSums(!is.na(rt)) > 0; rt <- rt[keep, , drop = FALSE]; x <- x[keep, , drop = FALSE]
  nit <- ncol(rt); k <- as.integer(factor(cls)); nc <- max(k)
  kt <- as.integer(factor(grepl("_3d_", cls))); nt <- max(kt)
  constrain <- c(k, nc + k, 2 * nc + kt, 2 * nc + nt + 1, 2 * nc + nt + 2)
  fit <- tryCatch(suppressMessages(diffIRT(rt, x, model = "Q", constrain = constrain, se = TRUE, control = list(nq = c(7, 15), trace = 0))),
                  error = \(e) NULL)
  if (is.null(fit) || fit$conv != 0 || anyNA(fit$std.err)) return(NULL)
  first <- match(1:nc, k)
  S <- vcov(fit)                                         # covariance of the internal (log) parameters, by free-parameter id
  vi <- nc + 1:nc
  items <- tibble(item_uid = levels(factor(cls)), v = fit$par[nit + first], v_se = fit$std.err[nit + first],
                  logv = log(v), n_obs = as.integer(tapply(colSums(!is.na(rt)), k, sum)))
  # check: SE of v equals v * sd(log v) from the covariance matrix
  stopifnot(all(abs(items$v_se / items$v - sqrt(diag(S)[vi])) < 1e-3))
  list(label = label, min_n = min_n, n = nrow(rt), n_trials = sum(!is.na(rt)), items = items, S = S[vi, vi, drop = FALSE],
       minus2LL = fit$totLL, omega = tail(fit$par, 2), ter = fit$par[2 * nit + match(1:nt, kt)])
}

# GLS slope of log v on angle (per 40 degrees), with stimulus-specific intercepts and a separate slope for each stimulus type
slopes_gls <- function(res, angles = c(40, 80, 120), types = c("2d", "3d")) {
  d <- res$items |> mutate(type = sub("mrot_(..)_.*", "\\1", item_uid), stim = sub("mrot_.._(.*)_\\d+", "\\1", item_uid),
                           angle = as.numeric(sub(".*_", "", item_uid)) / 40)
  map_dfr(types, \(ty) {
    idx <- which(d$type == ty & (d$angle * 40) %in% angles)
    dd <- d[idx, ]
    if (nrow(dd) < 3 || n_distinct(dd$angle) < 2) return(tibble(type = ty, slope = NA_real_, se = NA_real_, n_classes = nrow(dd)))
    X <- cbind(sapply(unique(dd$stim), \(z) as.numeric(dd$stim == z)), angle = dd$angle)
    Si <- solve(res$S[idx, idx, drop = FALSE])
    V <- solve(t(X) %*% Si %*% X); b <- V %*% t(X) %*% Si %*% dd$logv
    tibble(type = ty, slope = b["angle", 1], se = sqrt(V["angle", "angle"]), n_classes = nrow(dd))
  })
}
slope_tab <- function(res) bind_rows(
  slopes_gls(res, c(40, 80, 120)) |> mutate(range = "40-120"),
  slopes_gls(res, c(20, 40, 80, 120, 160), types = "2d") |> mutate(range = "all 2D angles"))

strata <- list()
add <- \(label, rows, group, level) { r <- fit_stratum(rows, label); cat(label, ":", if (is.null(r)) "no fit" else paste("min column n", r$min_n, ", persons", r$n, ", trials", r$n_trials), "\n")
  if (!is.null(r)) strata[[label]] <<- c(r, list(group = group, level = level)) }

both <- c("mpieva-de", "uniandes-co-bogota", "western-ca")       # datasets that used both formats
fmt <- \(a) ifelse(a, "adaptive", "fixed")
for (f in c(FALSE, TRUE)) add(paste("format (3 datasets):", fmt(f)), which(runs$dataset %in% both & runs$adaptive == f), "format, within datasets", fmt(f))
for (f in c(FALSE, TRUE)) add(paste("format (all datasets):", fmt(f)), which(runs$adaptive == f), "format, all datasets", fmt(f))
for (ds in both) for (f in c(FALSE, TRUE)) add(paste("format in", ds, fmt(f)), which(runs$dataset == ds & runs$adaptive == f), paste("format in", ds), fmt(f))
bands <- cut(runs$age, c(5, 8, 11, 14), right = FALSE, labels = c("5-7", "8-10", "11-13"))
for (b in levels(bands)) add(paste("age", b), which(bands == b), "age band", b)
col_sites <- c("uniandes-co-bogota", "uniandes-co-rural")
add("age 5-7, Colombian sites", which(bands == "5-7" & runs$dataset %in% col_sites), "age band, Colombia", "5-7")
add("age 8-13, Colombian sites", which(bands != "5-7" & runs$dataset %in% col_sites), "age band, Colombia", "8-13")
for (ds in unique(runs$dataset)) add(paste("dataset", ds), which(runs$dataset == ds), "dataset", ds)
add("all runs", seq_len(nrow(runs)), "all", "all")

tab <- imap_dfr(strata, \(r, nm) slope_tab(r) |> mutate(stratum = nm, group = r$group, level = r$level, n_persons = r$n, n_trials = r$n_trials))
cat("\nAngle slope of log v (per 40 degrees; GLS):\n")
print(as.data.frame(tab |> filter(range == "40-120") |> transmute(stratum, type, n_persons, n_trials, slope = round(slope, 3), se = round(se, 3))), right = FALSE)

# difference between formats (fixed minus adaptive), independent fits
fmt_diff <- tab |> filter(range == "40-120", startsWith(group, "format")) |>
  select(group, level, type, slope, se) |> pivot_wider(names_from = level, values_from = c(slope, se)) |>
  mutate(diff_fixed_minus_adaptive = slope_fixed - slope_adaptive, se_diff = sqrt(se_fixed^2 + se_adaptive^2),
         z = diff_fixed_minus_adaptive / se_diff)
cat("\nFormat difference in angle slope (fixed - adaptive):\n"); print(as.data.frame(mutate(fmt_diff, across(where(is.numeric), \(z) round(z, 3)))), right = FALSE)

# sensitivity of the sparse strata to the column threshold: 40, 60 and 100 trials per column
sparse <- list(`format in western-ca fixed` = which(runs$dataset == "western-ca" & !runs$adaptive),
               `format in western-ca adaptive` = which(runs$dataset == "western-ca" & runs$adaptive),
               `dataset uniandes-co-rural` = which(runs$dataset == "uniandes-co-rural"),
               `age 5-7, Colombian sites` = which(bands == "5-7" & runs$dataset %in% col_sites))
sens <- imap_dfr(sparse, \(rows, nm) map_dfr(c(40, 60, 100), \(n) {
  r <- fit_stratum(rows, nm, n)
  if (is.null(r)) NULL else slopes_gls(r) |> mutate(stratum = nm, min_n = n, n_trials = r$n_trials)
}))
cat("\nSensitivity to the minimum trials per column:\n")
print(as.data.frame(sens |> transmute(stratum, min_n, type, n_trials, slope = round(slope, 3), se = round(se, 3))), right = FALSE)

# --- reliability on the corrected (empirical) basis: var(est) / (var(est) + mean(SE^2)), by dataset
fit_pref <- read_rds(here("models/diffirt_q_rtmin0.5_fast_nall_nq7-15_se_tergroup0.3.rds"))$fit
sc <- factest(fit_pref, type = "EAP", se = TRUE)
pers <- bind_cols(runs, tibble(log_theta = log(sc[, 3]), se_log_theta = sc[, 4] / sc[, 3], log_gamma = log(sc[, 1]), se_log_gamma = sc[, 2] / sc[, 1])) |>
  left_join(read_rds(here("models/mrot_scores.rds")) |> filter(model_set == "multigroup_dataset") |>
              select(run_id, theta_2pl = metric_value, se_2pl = metric_se), by = "run_id")
rxx <- \(est, se) var(est) / (var(est) + mean(se^2))
rel <- bind_rows(pers, pers |> mutate(dataset = "all datasets")) |>
  summarise(`2PL theta` = rxx(theta_2pl, se_2pl), `Q log theta` = rxx(log_theta, se_log_theta),
            `Q log gamma` = rxx(log_gamma, se_log_gamma), n = n(), .by = dataset)
paper <- read_rds(here("models/mrot_rxx.rds")) |>
  filter(model_set == "multigroup_dataset", subset == "all_items", itemtype == "2pl") |>
  mutate(dataset = gsub("_", "-", sub("_main$", "", sub("^pilot_", "", group)))) |>
  select(dataset, `paper 2PL empirical (all assessments)` = rxx_empirical, `paper 2PL fitted` = rxx_fitted)
rel <- left_join(rel, paper, by = "dataset")
cat("\nEmpirical reliability by dataset:\n"); print(as.data.frame(mutate(rel, across(where(is.numeric), \(z) round(z, 3)))), right = FALSE)

write_rds(list(strata = map(strata, \(r) r[c("label", "min_n", "n", "n_trials", "items", "minus2LL", "omega", "ter", "group", "level")]),
               slopes = tab, format_diff = fmt_diff, sensitivity = sens, reliability = rel), here("models/diffirt_strata.rds"))
