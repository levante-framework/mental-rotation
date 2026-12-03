# 3D vs 2D overall response time at the angles both item types were administered
# at, as a ratio (3D / 2D). Shared by the Results (_02_angle_sensitivity.qmd) and
# Section S4 of the supplement, so the two cannot disagree.
#
# mrot_lme_data carries sum contrasts on item_group, under which the coefficient
# is a deviation from the grand mean (half the 2D-3D difference), so the factor
# is rebuilt here to make the coefficient the 3D-vs-2D contrast directly.

dim_ratio_fit <- function(lme_data) {
  shared_angles <- lme_data |>
    dplyr::distinct(item_group, angle) |>
    dplyr::count(angle) |>
    dplyr::filter(n == dplyr::n_distinct(lme_data$item_group)) |>
    dplyr::pull(angle)
  dim_data <- lme_data |>
    dplyr::filter(angle %in% shared_angles) |>
    dplyr::mutate(item_group = factor(as.character(item_group), levels = c("2d", "3d")))
  dim_mod <- lme4::lmer(log_rt ~ item_group + factor(angle) + (1 | user_id),
                        data = dim_data, REML = FALSE,
                        control = lme4::lmerControl(optimizer = "bobyqa"))
  ratio <- stats::coef(summary(dim_mod)) |>
    tibble::as_tibble(rownames = "term") |>
    dplyr::filter(startsWith(term, "item_group")) |>
    dplyr::transmute(estimate = Estimate, std.error = `Std. Error`, statistic = `t value`,
                     ratio = exp(abs(Estimate))) |>
    as.list()
  list(shared_angles = shared_angles, ratio = ratio)
}
