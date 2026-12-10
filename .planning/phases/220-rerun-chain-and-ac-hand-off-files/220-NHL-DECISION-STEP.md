# Phase 220 step: rerun after the NHL Final.Decision (decision 2026-12-10)

- Rule: Final.Decision `NHL` = counted as NHL (`tr_hl_dx` FALSE, `tr_nhl_dx` TRUE); excluded from the HL cohort. See `.planning/phases/219-cohort-rules/219-01-SUMMARY.md`, "Addition 2026-12-10 (NHL decision)".
- Place in the chain: with the other Phase 217-219 changes, back up first, then R/47 (writes `confirmed_hl_cohort.rds`) and everything downstream, then R/142 (`gantt_episodes_180`), R/193, R/88.
- Files that change: `gantt_episodes_180` and `confirmed_hl_cohort.rds` lose the NHL-decision patients (a count of 1-10); every cohort-based output follows (R/47 summaries, R/14 cohort, R/142 export and detail, R/52, R/53, R/203, workbooks and memos that count the cohort). `tr_hl_dx` / `tr_nhl_dx` show FALSE / TRUE for these patients.
- Checks after the rerun: R/219 `DX-03 OK` line; cohort before decision equals the earlier 9,179; R/88 DX-03 check passes.
