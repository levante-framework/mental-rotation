# Robustness of the age and sex results to the invariance model behind theta.
# The reported results use theta from the scalar model. This refits the same
# ability model (as in _03_sex_diffs.qmd) with theta from the metric model.
# Shared by the main text and Section S6 of the supplement, so the two cannot
# disagree. Needs mrot_df, runs_filtered and sex_data_cleaned from
# _00_data_prep.qmd.

theta_robustness_fit <- function(mrot_df, runs_filtered, sex_data_cleaned) {
  metric_scores <- readr::read_rds(here::here("models/mrot/multigroup_dataset/all_items/mrot_2pl_f1_metric.rds"))@scores |>
    dplyr::select(run_id, metric_value = ability)

  theta_robustness <- function(scores) {
    d <- scores |>
      dplyr::select(run_id, metric_value) |>
      dplyr::inner_join(runs_filtered, by = "run_id") |>
      dplyr::inner_join(sex_data_cleaned, by = "user_id") |>
      dplyr::filter(!is.na(sex)) |>
      dplyr::mutate(sex = factor(sex), site_label = factor(site_label), task = "mrot") |>
      dplyr::rename(ability = metric_value)
    contrasts(d$sex) <- contr.sum(levels(d$sex))
    m <- lme4::lmer(ability ~ age * sex * site_label + (1 | user_id), data = d)
    comps <- marginaleffects::comparisons(m, newdata = d, re.form = NA,
                                          variables = list(sex = "pairwise", age = 1), by = "task") |>
      tibble::as_tibble()
    slope_diff <- marginaleffects::slopes(m, newdata = d, re.form = NA, variables = "age",
                                          by = "sex", hypothesis = difference ~ pairwise) |>
      tibble::as_tibble()
    list(age_sd = sprintf("%.2f", comps$estimate[comps$term == "age"] / sd(d$ability)),
         sex_p = comps$p.value[comps$term == "sex"],
         age_sex_p = slope_diff$p.value)
  }

  paired <- mrot_df |>
    dplyr::select(run_id, scalar = metric_value) |>
    dplyr::inner_join(metric_scores, by = "run_id")
  # within each site the two agree more closely, since only the metric model
  # leaves site means unestimated
  r_within <- paired |>
    dplyr::inner_join(dplyr::distinct(runs_filtered, run_id, site_label), by = "run_id") |>
    dplyr::summarise(r = cor(scalar, metric_value), .by = site_label) |>
    dplyr::pull(r)

  list(rob = list(scalar = theta_robustness(mrot_df),
                  metric = theta_robustness(metric_scores)),
       r_overall = cor(paired$scalar, paired$metric_value),
       r_within_min = min(r_within))
}
