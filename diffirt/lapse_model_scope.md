# Scope: a fast-guess (lapse) component for diffIRT

Status: proposal. Nothing is implemented. Written against diffIRT `a4899d1` (1.5.9000).

## Why

`09_fast_guess_check.R` shows that 3D responses under about 1.5 s are at or below chance (.41-.49, against .75 for responses over 3 s), also within a child and angle (.47 fast vs .77 slow at 40 degrees). They are about 6% of 3D trials. The Wiener model cannot make a cluster of fast chance-level responses, which is the likely source of the 3D misfit in report section 9 (10th percentile 0.5-0.6 s too fast, errors faster than correct responses, a 3D Ter of 0.16 s that is only weakly identified).

## The model

Each trial is a mixture. With probability pi_j (item j) the trial is a guess; otherwise it is the usual Wiener first-passage trial. For response x in {0,1} at time y:

    f_mix(y, x | person, j) = (1 - pi_j) * f_wiener(y, x | gamma_p, theta_p, a_j, v_j, Ter_j)  +  pi_j * g_j(y, x)

    g_j(y, x) = p_g * lambda_j * exp(-lambda_j * (y - t0))   for y > t0, with response probability p_g (x = 1) or 1 - p_g (x = 0)

- Guess RT: exponential shifted by `t0` (the trimming bound, a constant supplied by the user; 0.5 s here), rate lambda. This is one smooth parameter. A uniform RT on [t0, max RT], the Ratcliff & Tuerlinckx (2002) default, would put almost no density on 0.5-1.5 s and so could not explain these data; a shifted log-normal is the alternative if the exponential is too peaked.
- Response: p_g = .5 fixed by default. The sub-chance accuracy (.41 at 0.5-0.75 s, about 2.8 SE below .5) suggests a position bias; a free p_g is an option but is weakly identified and is left for later.
- The mixture is per trial inside the quadrature (the person's latent variables are still shared across the trials), so the likelihood stays a sum over nodes of a product over items, with each factor replaced by the log-sum-exp of two terms.
- A side benefit: the Wiener term is zero when y < Ter, which today forces every Ter below the item's fastest RT. With the guess term that is no longer a hard wall, and the 0.5 s trimming becomes less critical.

Heterogeneity: pi_j and lambda_j are item parameters, shared across item columns through the existing `constrain` mechanism (as Ter is). Person-specific lapse rates would need a third latent dimension (or a covariate such as age) and are out of scope; the posterior probability that each trial is a guess gives a post-hoc look at who guesses.

## Parameter layout

Keep the first `3*nit + 2` parameters as they are and append two blocks after them: logit(pi_j) at `3*nit+2+1 : 4*nit+2`, and log(lambda_j) at `4*nit+2+1 : 5*nit+2`. `lapse = FALSE` (the default) leaves the vector, the results and the fixtures exactly as now. New constraint vector length is `5*nit + 2`; `0` fixes a parameter at its value in `start` (e.g. pi = 0 for 2D classes, which reduces to the current model).

## What has to change

**C (`src/diffIRT.c`), about 1,200 lines now.** The per-trial log density is written out separately in each path, so the first step is to move it into one helper that returns log f_mix and the responsibility r = (1 - pi) f / f_mix of the Wiener component.

| Path | Function(s) | Change |
|---|---|---|
| Likelihood | `item_logf`, `subject_eval`, `LLdiff` | mixture in the item term |
| Non-adaptive gradient | `DERdiffAn` (passes 1 and 2) | Wiener derivatives times r; new terms for pi, lambda |
| Adaptive likelihood, gradient, moments | `aq_subject`, `aq_driver`, `LLdiffAQ`, `DERdiffAQ`, `AQmoments` | same; includes the capped-grid terms |
| Scores | `LLfacA`, `LLfacV`, `FACscore` (MAP), `LLpoints` (EAP, plausible values) | mixture in the item term |
| Fit statistics | `ddiffBase` users (`RTFit`) | add the guess part of each cell probability (closed form) |

Gradient: for the Wiener parameters, d log f_mix = r * d log f (the existing expressions times r at each node). For logit(pi): `pi (1 - pi) (g - f) / f_mix`. For log(lambda): `pi g (1/lambda - (y - t0)) lambda / f_mix`. Both are simple; the work is threading them through the pass-1 caches. Cost: one extra exp/log per node per trial, so a fit should take roughly 1.3-1.6 times as long (15 s now).

**R.** Argument `lapse = FALSE` plus `t0` (default: the smallest RT supplied, or the user's cutoff); `3*nit+2` is hard-coded in about 40 places (`diffIRT.r`, `get.start.r`, `likelihood.r`, `deriv.r`, `calcSubjLL.r`, `aqMoments.r`, `factest.r`, `posterior.r`, `RespFit.r`, `RTFit.r`, `PersonFit.r`, `QQdiff.r`, `predict.diffIRT.r`). Specific points:
- Starts: pi = .02 (logit -3.9), lambda = 2 per s (mean guess RT 0.5 s above `t0`).
- Restart rule: `control$restart` resets parameters that moved more than 5 log units. A pi that heads to 0 (logit to -10) is legitimate and must not trigger it; exclude the pi block.
- Standard errors: delta method for pi (`pi (1 - pi)`) and lambda (`lambda`). A pi at 0 gives a singular Hessian; report NA for it and suggest fixing it.
- `print`, `summary`, `coef`, `vcov`, `anova` and the parameter count (AIC/BIC) need the new names.
- `simdiff`: draw a guess with probability pi and an RT from the shifted exponential. The Wiener branch should also use an exact sampler, because the rejection sampler is what makes `PersonFit` fail on slow persons today.
- `predict`, `QQdiff`, `RespFit`, `PersonFit`: first version stops with a clear message for `lapse = TRUE` fits (except as listed below), and these are added in a later step.

## Phases

1. **Core fit.** Helper plus likelihood, gradient (non-adaptive and adaptive), R plumbing, `simdiff`. Done when: `lapse = TRUE` with pi fixed at 0 reproduces current likelihoods and fits to 1e-10; analytic gradient matches numeric (the existing `test-gradient.R` pattern); recovery simulation (20 items, N = 500/1000, pi = .05, lambda = 2, D and Q) shows small bias and SE/SD about 1, as in `sim/recovery.R`.
2. **Scores and fit.** `factest` (MAP, EAP, PV), `RTFit` with the guess part, `predict`/`QQdiff`, per-trial posterior probability of being a guess. Null calibration of `RTFit` under the mixture, as in `sim/fit_statistics.R`.
3. **PersonFit.** Reference distribution by pattern with trimming applied; exact Wiener sampler; power simulation against rapid guessing now that the model contains it.
4. **Mental-rotation re-analysis.** Fit Q with pi for 2D and 3D (4 extra parameters, or 2 if pi is shared) and lambda shared; compare -2LL/BIC; check that Ter(3D) rises and the 3D PPC and `RTFit` improve; rerun reliability, the replication of the age/sex/site results and the strata. Possibly relax the 0.5 s trimming to the original 0.25 s.

Phases 1-2 are the bulk of the work; phase 3 is small once the simulator is fixed.

## Risks and checks

- **Identification.** pi, lambda and Ter can trade off: a fast tail can be a small Ter or a guess. Profile the likelihood over pi and compare fits with pi fixed; use shared lambda and pi by 2D/3D rather than per item. Report the Hessian condition number.
- **Guesses concentrated in a few persons.** With item-level pi, a child who guesses on most trials is not captured. Check the distribution of the per-person mean guess probability; if skewed, a person-level extension (age covariate or a mixture over persons) becomes the next step.
- **Exponential versus other shapes.** Compare the fitted guess density with the observed fast-RT histogram of near-chance responses.
- **Truncation.** Observed data are trimmed at `t0` and at the 30 s limit; neither component is renormalised (the current Wiener model is not either). Small, but worth a note.
- **Behaviour changes.** None with `lapse = FALSE`; fixtures and published fits stay identical.

## Decisions needed

1. Guess RT density: shifted exponential (recommended), shifted log-normal, or uniform.
2. Guess response probability: fixed .5 (recommended) or free.
3. Granularity of pi: by 2D/3D (recommended, as Ter), per item class, or one global value.
4. Whether to start with phases 1-2 only and build `PersonFit` afterwards (recommended).
