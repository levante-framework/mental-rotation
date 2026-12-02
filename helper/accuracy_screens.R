# Accuracy screens for the age gradient in angular sensitivity: one 2D angle
# slope per assessment, averaged within age bands after excluding assessments
# near chance. Used by the supplement (Tables S10.1 and S10.2) and by the paper's
# Discussion. Needs mrot_rt_trial, deg (angle unit) and min_trials in the
# calling environment, and the tidyverse loaded.

# Run-level accuracy must be computed before restricting to correct responses,
# so it is taken from the full trial set rather than from mrot_lme_data.
# angle_sc is added here rather than inherited: mrot_rt_trial carries raw angle
# only, and mrot_lme_data has already dropped incorrect trials, which are needed
# below to compute each assessment's accuracy.
guess_trials <- mrot_rt_trial |>
  filter(is.finite(log_rt), trial_number != 1, !is.na(angle)) |>
  mutate(angle_sc = (angle - mean(angle)) / deg)

# A flat accuracy cut-off applies the same bar to an assessment of 12 trials and
# one of 80, where the same proportion correct is far weaker evidence of
# above-chance performance. The binomial screen instead asks, for each
# assessment, whether that many correct responses out of that many trials is
# unlikely under random responding, so the bar adapts to the trial count.
guess_run_acc <- guess_trials |>
  summarise(n_tr = n(), n_corr = sum(correct), acc = mean(correct), .by = run_id) |>
  filter(n_tr >= min_trials) |>
  mutate(p_chance = pbinom(n_corr - 1, n_tr, 0.5, lower.tail = FALSE),
         above_chance = p_chance < .05)

guess_acc_by_age <- guess_trials |>
  distinct(run_id, age_group) |>
  inner_join(guess_run_acc, by = "run_id") |>
  summarise(acc = mean(acc), .by = age_group) |>
  arrange(age_group)

# One angle slope per assessment, from 2D items only. Assessments contributing
# fewer than three distinct angles or eight trials cannot support a slope.
guess_run_slopes <- guess_trials |>
  filter(correct == 1, item_group == "2d") |>
  inner_join(guess_run_acc |> select(run_id, acc, above_chance), by = "run_id") |>
  nest(d = -c(run_id, site_label, age_group, acc, above_chance)) |>
  mutate(slope = map_dbl(d, \(x) if (n_distinct(x$angle_sc) < 3 || nrow(x) < 8) NA_real_
                         else coef(lm(log_rt ~ angle_sc, data = x))[["angle_sc"]])) |>
  select(-d) |>
  filter(!is.na(slope))

stopifnot(nrow(guess_run_slopes) > 0)

# Screens are kept as an ordered list of (label, predicate) pairs so the flat
# cut-offs and the binomial screen can be reported side by side in one table.
guess_screens <- list(
  list(label = "all assessments", f = \(d) d),
  list(label = "acc >= 0.60",  f = \(d) filter(d, acc >= 0.60)),
  list(label = "acc >= 0.75",  f = \(d) filter(d, acc >= 0.75)),
  list(label = "acc >= 0.85",  f = \(d) filter(d, acc >= 0.85)),
  list(label = "above chance", f = \(d) filter(d, above_chance))
)
guess_screen_levels <- map_chr(guess_screens, "label")

guess_summarise <- function(df, ...) {
  df |> group_by(...) |>
    summarise(n = dplyr::n(), m = mean(slope),
              se = sd(slope) / sqrt(dplyr::n()), .groups = "drop") |>
    mutate(cell = sprintf("%.3f [%.3f, %.3f]", m, m - 1.96 * se, m + 1.96 * se))
}

guess_by_age <- guess_screens |>
  map(\(s) guess_run_slopes |> s$f() |> guess_summarise(age_group) |>
        mutate(thresh = s$label)) |>
  list_rbind() |>
  mutate(thresh = factor(thresh, levels = guess_screen_levels))

# assessments surviving each screen, for the retention comparison in the text
guess_retained <- guess_screens |>
  map(\(s) tibble(thresh = s$label, n = nrow(s$f(guess_run_slopes)))) |>
  list_rbind()
guess_ret <- function(label) {
  i <- match(label, guess_retained$thresh); stopifnot(!is.na(i))
  guess_retained[i, ]
}

# oldest minus youngest band, at each threshold
guess_gradient <- guess_by_age |>
  group_by(thresh) |>
  arrange(age_group, .by_group = TRUE) |>
  summarise(gradient = last(m) - first(m), .groups = "drop")

# looked up by label rather than by vector name, so a change in factor ordering
# or threshold labelling fails loudly here rather than silently mismatching
guess_grad <- function(label) {
  i <- match(label, guess_gradient$thresh)
  stopifnot(!is.na(i))
  guess_gradient$gradient[i]
}
