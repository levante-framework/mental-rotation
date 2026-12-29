# mirt invariance terms for each level of cross-site constraint, shared by 02
# and 03. `trials` are the names of the trials (data columns) being modeled.
#
# These replace levantemodels' own table, whose metric model is only "slopes".
# That leaves every site's latent variance fixed at 1, so equal slopes would
# also require equal spread of ability at every site. The metric model would
# then not contain the scalar model, which frees the variances, and comparing
# the two would not test equality of difficulties. Metric here frees the
# variances. (Means stay fixed: with site-specific difficulties they are not
# identified.)
#
# The partial scalar model holds the 2D items fully invariant and frees only the
# difficulties of the 3D items. Naming a trial constrains all its parameters
# across sites; the shared 2D items identify the site means and variances.
invariance_terms <- function(trials) {
  list(
    configural = "",
    metric     = c("slopes", "free_var"),
    partial    = c("slopes", "free_means", "free_var",
                   grep("_2d_", trials, value = TRUE)),
    scalar     = c("free_means", "free_var", "intercepts", "slopes")
  )
}

# Fit the multigroup models and save their records, for one grouping variable.
# This follows levantemodels::fit_task_models_multigroup() and writes the same
# files, but uses the terms above, which that function does not let us supply.
#
# Each model is fit to the trials with variable responses in every group
# ("overlap_items"). It is then extended to all trials ("all_items") for scoring:
# every trial takes the parameters estimated for its item, and only the group
# means and variances are estimated again.
fit_multigroup <- function(task_data, models, priors, task, group, registry_dir) {
  trials <- task_data |>
    dplyr::filter(item_task == task) |>
    tidyr::unnest(data) |>
    dplyr::rename(group = dplyr::all_of(group)) |>
    dplyr::mutate(item_uid = as.character(item_uid)) |>
    dplyr::filter(!is.na(correct))

  prep <- function(df) {
    wide <- levantemodels::to_mirt_shape_grouped(df)
    inst <- dplyr::distinct(df, item_inst, chance)
    list(df = df, group = wide$group, data = dplyr::select(wide, -group),
         guess = inst$chance)
  }
  all_items <- trials |> levantemodels::dedupe_items() |>
    levantemodels::remove_no_var_items() |> prep()
  overlap <- all_items$df |> levantemodels::remove_nonshared_items() |>
    levantemodels::remove_no_var_items_bygroup() |> prep()

  fit <- function(d, itemtype, invariance, ...) {
    mirt::multipleGroup(data = d$data, itemtype = itemtype, group = d$group,
                        invariance = invariance, guess = d$guess, verbose = FALSE,
                        technical = list(NCYCLES = 5000), ...)
  }
  model_str <- function(d, itemtype, nfact) {
    mirt::mirt.model(levantemodels::generate_model_str_numeric(
      d$df, d$data, itemtype, nfact, priors))
  }
  save_record <- function(mod, d, subset, file) {
    stopifnot(mirt::extract.mirt(mod, "converged"))
    dir <- file.path(registry_dir, task, paste0("multigroup_", group), subset)
    dir.create(dir, recursive = TRUE, showWarnings = FALSE)
    readr::write_rds(levantemodels::modelrecord(mod, rownames(d$data)),
                     file.path(dir, file), compress = "gz")
  }

  purrr::pwalk(models, function(nfact, itemtype, invariance) {
    message(glue::glue("fitting {task} by {group}: {itemtype} {invariance}"))
    file <- glue::glue("{task}_{tolower(itemtype)}_f{nfact}_{invariance}.rds")

    mod <- fit(overlap, itemtype, invariance_terms(colnames(overlap$data))[[invariance]],
               model = model_str(overlap, itemtype, nfact))
    save_record(mod, overlap, "overlap_items", file)
    # site-specific parameters for every item cannot be used for scoring
    if (invariance == "configural") return()

    item_of <- dplyr::distinct(all_items$df, item = as.character(item_inst), item_uid)
    fixed <- mirt::mod2values(mod) |>
      dplyr::filter(item != "GROUP") |>
      dplyr::mutate(item = as.character(item)) |>
      dplyr::left_join(item_of, by = "item") |>
      dplyr::distinct(group, item_uid, name, fixed_value = value)
    pars <- fit(all_items, itemtype, invariance_terms(colnames(all_items$data))[[invariance]],
                pars = "values", model = model_str(all_items, itemtype, nfact)) |>
      dplyr::left_join(item_of, by = "item") |>
      dplyr::left_join(fixed, by = c("group", "item_uid", "name")) |>
      dplyr::mutate(est = est & is.na(fixed_value),
                    const = dplyr::if_else(is.na(fixed_value), const, "none"),
                    value = dplyr::coalesce(fixed_value, value)) |>
      dplyr::select(-item_uid, -fixed_value)
    attr(pars, "itemtype") <- itemtype
    # model defaults to 1 factor, as the structure is given by pars
    # mirt rejects terms that name trials whose parameters are all fixed, so the
    # partial model uses the scalar terms here. They cannot affect the fixed item
    # parameters, which is checked below.
    if (invariance == "partial") invariance <- "scalar"
    mod_all <- fit(all_items, itemtype, invariance_terms(NULL)[[invariance]], pars = pars)
    is_item <- pars$item != "GROUP"
    stopifnot(isTRUE(all.equal(mirt::mod2values(mod_all)$value[is_item],
                               pars$value[is_item])))
    save_record(mod_all, all_items, "all_items", file)
  })
}
