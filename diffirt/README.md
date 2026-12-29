# Diffusion IRT on the mental rotation data

Fits the Q-diffusion IRT model (Molenaar, Tuerlinckx & van der Maas, 2015) to the trial-level accuracy and response times,
using the optimised local `diffIRT` (`~/Documents/GitHub/diffIRT`, branch `main`, commit `cc3a002`, version 1.6.0).

## Setup

The optimised package is installed in its own library so it does not replace other installs:

```bash
rsync -a --exclude='.git' --exclude='*.o' --exclude='*.so' ~/Documents/GitHub/diffIRT/ /tmp/diffirt_src/
mkdir -p ~/Library/R/diffirt-fast && R CMD INSTALL --library=$HOME/Library/R/diffirt-fast /tmp/diffirt_src
```

The original code (commit `1fdcda4`) can be installed the same way into `~/Library/R/diffirt-orig`. Note that the diffIRT in the
default R library is also the optimised build (it exports `FACscore`), so it cannot serve as the baseline.
The build used OpenMP (Homebrew `libomp`). With Homebrew clang 23 the 1.6.0 library failed to load (`mis-aligned LINKEDIT string pool`); Apple's clang (`CC = /usr/bin/clang`, `SHLIB_OPENMP_CFLAGS = -Xclang -fopenmp`) worked.

## Scripts

1. `01_prepare_data.R [rt_min]` builds person x item matrices (`data/diffirt_mats*.rds`): persons are the 1,158 assessments, columns are
   stimulus x occurrence within the run (81 columns, as in the paper's `all_items` IRT models), cells are accuracy and RT in seconds. Trials with
   RT < `rt_min` (default 0.25 s) or at the 30 s time limit are dropped.
2. `02_fit_diffirt.R model n lib nq se ter` fits the model. Slope (`a`), drift (`v`) and non-decision time (`Ter`) are shared across the columns of an
   item class (stimulus x angle, 12 classes), as in the paper's IRT models. Set `DIFFIRT_MATS` to use a different matrix file.
3. `03_diffirt_checks.R` scores persons from a fit with `factest` and compares them with the paper's 2PL scores. `04_diffirt_summary.R` tabulates the preferred fit (item-class parameters with SEs) and saves its EAP scores with posterior SDs (MAP scores kept as `*_map`).

4. `06_rt_fit_checks.R` simulates data from the fitted models (Q, Q with Ter per class, D) and compares RT quantiles and accuracy; `07_rt_information.R` tests whether RT adds information (split-half and test-retest). `08_diffirt_strata.R` refits the model within strata (testing format, age band, dataset) to estimate the angle effect through item drift, and computes reliability on main's corrected basis. `05_diffirt_paper_analyses.R` re-runs the paper's age x sex x site ability model with the diffusion scores (writes `models/diffirt_paper_results.rds`). `diffirt_report.Rmd` is the walkthrough report: data preparation, constraints and start values, the fit, item parameters, the comparison with the
   paper's 2PL estimates, the person parameters, and the replication of the paper's age, sex and site results. Render it with `Rscript --vanilla -e 'rmarkdown::render("diffirt/diffirt_report.Rmd")'`
   (it refits the model, about 10 s, and reads `models/mrot_coef.rds` and `models/mrot_scores.rds`).

## Results

Everything below holds for diffIRT commit `cc3a002` (version 1.6.0). Re-running scripts 01, 02 (the three main fits), 04-07 and 09 with it reproduces the saved results from `a4899d1` exactly; only the stratified fits of `08` change, because 1.6.0 can start columns that are below chance. The files were first produced with `a4899d1` (version 1.5.9000: adaptive Gauss-Hermite quadrature, corrected standard errors, analytic gradient; EAP scores, plausible values and `RTFit`). The model fits are identical to those of `f7e04c7` (same estimates and SEs to the last digit), so only the person scores and the fit checks were redone: scores are now posterior means (EAP) on each person's adaptive grid (earlier runs used MAP scores on the fixed grid), the posterior predictive check draws plausible values, and `RTFit` is added. The report `diffirt_report.Rmd` has the tables, figures and caveats. Builds before `f7e04c7` underestimated the person scale
parameters (omega_theta 0.64 instead of 0.76) and, before `7968a61`, reported wrong standard errors for constrained models; the older fits are kept as `*_nonadaptive-7968a61.rds` and `*_build-b244ac4.rds`, and the `f7e04c7` copies of the three refitted models as `*_build-f7e04c7.rds`.

**Fitting.** 1,158 assessments, 81 columns, Q model, item classes sharing a, v and Ter (Ter by 2D/3D), fast responses < 0.5 s dropped (1.3% of trials): 7 s, converged, 28 parameters, -2LL = 253,146. The default start now finds the optimum; with the earlier builds Ter
ran to 0 unless it was started at 0.3 s, and raising the fast-response cutoff just moves Ter (about 0.7 s below the cutoff). The original package did not finish a 70-person subset in 20 minutes (0.7 s with the optimised build).
Ter = 0.358 s for 2D (SE 0.004) and 0.161 s for 3D (SE 0.010); omega_gamma = 0.249, omega_theta = 0.763. Item drift `v` rises with angle (1.2-3.5 for 2D, 5.9-11.9 for 3D; SEs 0.04-0.11 and 0.19-0.47), in `models/diffirt_item_params.rds`.

**Comparison with the 2PL.** `v` is a difficulty: across the 12 item classes log `v` correlates .96 with the 2PL difficulty (.90 within 2D). The 2PL discrimination has no counterpart (the Q slope 1/(a*v) falls as `v` rises, while 2PL slopes rise with angle; r = -.84 within 2D). The 2PL predicts accuracy slightly
better (Brier .127 vs .132). Person drift correlates .87 with the 2PL ability and .43 with age (.35 for the 2PL); gamma is unrelated to age but is mostly a response-time level parameter (Spearman .89 with mean log RT).

**Do the paper's age, sex and site results replicate?** (`05_diffirt_paper_analyses.R`, 929 runs, effects in SD units.) Yes. The 2PL row reproduces the paper (age 0.23 SD/yr, sex 0.00). Drift: age 0.25 SD/yr, sex +0.08 (95% CI -0.03 to 0.19; 2PL: +/-0.11), age x sex null, sex x site interaction null for
every score (p .47-.83), site contrasts within about 0.1 SD of the 2PL ones. Boys are faster (mean log RT -0.17 SD, p = .009) but not more accurate; gamma is -0.12 SD lower for boys (p = .05, interval just touching zero).

**D vs Q.** The D model fits as easily as Q (6 s, 28 parameters) but -2LL is 255,172 vs 253,146, so Q is strongly preferred. D difficulties match the 2PL even more closely (r = .98).

**RT fit** (`06_rt_fit_checks.R`, posterior predictive simulation). 2D RT quantiles within about 0.1-0.2 s. For the 3D classes a Wiener process spreads the RT distribution too widely (10th percentile 0.5-0.6 s too fast, 90th percentile 0.9 s too slow on average) and 3D errors are much faster than correct responses in the data (0.7-1.0 s)
by more than the model reproduces; Q also overpredicts accuracy on hard 2D classes by 3-6 points (D does not, but D's RT quantiles are worse). The formal `RTFit` test rejects 80-81 of 81 columns for all three models (overall chi-square 6,499 for Q, 6,540 for Q with a Ter per class, 6,607 for D, on 1,539 df), so it ranks models more than it judges fit. `PersonFit` could not be used: its simulator (`simdiff`) fails for the slow persons on the 3D items. Trial-to-trial variability in Ter or a contaminant (fast guess) component would be the natural extensions; diffIRT has neither.

**Does RT add information?** (`07_rt_information.R`.) Split-half reliability is .90 for both the 2PL and the Q drift score; adding the Q scores raises cross-half R-squared by 1-3 points; test-retest stability is .70 for both (n = 121 children), .62 vs .53 after adjusting for age. RT adds little for measuring ability.

**Re-analyses after main's updates** (`08_diffirt_strata.R`; report section 11). The angle effect is the slope of log v on angle per 40 degrees. Format: pooled over the three datasets that used both formats the 2D slope looks steeper for adaptive runs (0.33 vs 0.20), but that cannot be separated from site; within sites the 2D slope is steeper for adaptive runs at western-ca
(fixed minus adaptive -0.22, SE 0.07; 63 and 131 runs) but not detectably so at mpieva-de (2D -0.09, SE 0.06; 3D +0.04, SE 0.05), so the evidence for a format effect is suggestive only. The 3D slope at uniandes-co-rural is 0.39 (SE 0.08), not the earlier 0.71, which came from dropping sparse columns; 3D slopes of the sparse strata depend on the column threshold (0.33-0.71 there). Age: the youngest children's 3D slope is clearly above zero when all sites are pooled (0.37, SE 0.06); for the 5-7-year-olds at the Colombian sites 3D accuracy at 80 and 120 degrees is at chance (.51, .54), so the Q model gives no usable 3D slope (their 2D slope is 0.40, SE 0.05), which is
consistent with main's flat 3D RT slope there. Reliability on main's empirical basis: Q drift .84-.90 vs 2PL .83-.89 by dataset, but model-based SEs depend on the Wiener model (which misfits 3D RTs) and the model-free split-half is equal.
