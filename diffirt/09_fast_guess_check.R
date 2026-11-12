# Is there a fast-guess (contaminant) component? Accuracy as a function of response time, by item class and age band.
# Under a Wiener process with an unbiased start and a person's parameters fixed, fast responses are not less accurate
# than slow ones for the same person and item beyond what the person x item mix gives; near-chance accuracy (.5) in the
# fastest RT bins is the signature of guessing. Chance is .5 here (two response options).
#   Rscript --vanilla diffirt/09_fast_guess_check.R      (writes models/diffirt_fast_guess.rds)
suppressMessages({library(dplyr); library(tidyr); library(readr); library(here)})
m <- read_rds(here("data/diffirt_mats_rtmin0.5.rds"))
ij <- which(!is.na(m$rt), arr.ind = TRUE)
d <- tibble(person = ij[, 1], item_uid = m$cols$item_uid[ij[, 2]], rt = m$rt[ij], correct = m$x[ij]) |>
  mutate(type = ifelse(grepl("_3d_", item_uid), "3D", "2D"), age = m$runs$age[person], dataset = m$runs$dataset[person],
         band = cut(age, c(5, 8, 11, 14), right = FALSE, labels = c("5-7", "8-10", "11-13")),
         bin = cut(rt, c(.5, .75, 1, 1.5, 2, 3, 5, 10, 31), right = FALSE))
# pooled by type and RT bin, then by angle (3D) and by age band
acc <- \(x, g) x |> summarise(n = n(), acc = mean(correct), se = sqrt(acc * (1 - acc) / n), .by = all_of(g)) |> arrange(across(all_of(g)))
by_type <- acc(d, c("type", "bin"))
d <- d |> mutate(angle = as.numeric(sub(".*_", "", item_uid)))
by_angle <- d |> filter(type == "3D") |> acc(c("angle", "bin"))
by_band <- d |> filter(type == "3D") |> acc(c("band", "bin"))
# within-person version: for persons with fast (<1 s) and slow (>=3 s) 3D responses at the same angle, accuracy of each
within <- d |> filter(type == "3D", rt < 1 | rt >= 3) |> mutate(speed = ifelse(rt < 1, "fast", "slow")) |>
  summarise(n = n(), acc = mean(correct), .by = c(person, angle, speed)) |>
  pivot_wider(names_from = speed, values_from = c(n, acc)) |> drop_na() |>
  summarise(persons_angles = n(), acc_fast = weighted.mean(acc_fast, n_fast), acc_slow = weighted.mean(acc_slow, n_slow), n_fast = sum(n_fast), n_slow = sum(n_slow), .by = angle)
p <- \(x) print(as.data.frame(mutate(x, across(where(is.numeric), \(z) round(z, 3)))), right = FALSE)
cat("Accuracy by RT bin and item type:\n"); p(by_type |> pivot_wider(id_cols = bin, names_from = type, values_from = c(n, acc)))
cat("\n3D accuracy by angle and RT bin:\n"); p(by_angle |> pivot_wider(id_cols = bin, names_from = angle, values_from = c(n, acc)))
cat("\n3D accuracy by age band and RT bin:\n"); p(by_band |> pivot_wider(id_cols = bin, names_from = band, values_from = c(n, acc)))
cat("\nWithin person x angle (3D), fast (<1 s) vs slow (>=3 s):\n"); p(within)
write_rds(list(by_type = by_type, by_angle = by_angle, by_band = by_band, within = within), here("models/diffirt_fast_guess.rds"))
