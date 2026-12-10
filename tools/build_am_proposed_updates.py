"""Build docs/analytic_manual/AnalyticManual_proposed_updates_20261209.docx (Phase 221).

Run from the repo root:  python -I tools/build_am_proposed_updates.py
Reads no study data. Counts below are copied from the committed Phase 216-219
SUMMARY files. Counts 1-10 print as "<11".
"""
import os
import docx
from docx.shared import RGBColor, Pt
from docx.oxml.ns import qn
from docx.oxml import OxmlElement

DATE = "2026-12-09"
OUT = os.path.join("docs", "analytic_manual", "AnalyticManual_proposed_updates_20261209.docx")
BLUE, ORANGE = "0021A5", "FA4616"
PENDING = "PENDING TEAM DECISION"
PLACEHOLDER = "PLACEHOLDER (HiPerGator result not in repo)"

# ---- counts (source: committed SUMMARY files) ---------------------------------
C = dict(
    cohort=9179, am_old_header=8420,                                          # 216-01
    rule_a_demog=9331, demog=9331, tr_nhl_only=152,                           # 216-01 close-out
    span7=8951,                                                               # 216-01
    tr_hl_only=712, tr_neither=127, tr_both=11, tr_nhl=152, tr_total=1002,    # 217-01 / 219-01
    hl_codes_old=13, hl_codes_new=14, nhl_codes=34,                           # 217-01
    dates_changed=402, dates_earlier=222, dates_later=180, dates_same=8777,   # 219-01 fix round 2
    pre_old=191, pre_new=301, preenc_old=300, preenc_new=413,                 # 219-01 fix round 2
    demog_masked=215, cohort_masked=207, raw_max_age=124,                     # 218-03
    tr2_rows=404, tr2_match=376, tr2_match_den=384, tr2_art_n=348, tr2_art_den=353,
    opt_a_gt89=189, opt_b_gt89=207, opt_diff=18,                              # 218-03
    mtx_wo_broad=727, mtx_wo_narrow=752, mtx_bv_broad=94, mtx_bv_narrow=99,   # 216-01
    abvd=16, avd_broad=17, avd_narrow=20,
    death_n=1237, death_ge14=242, death_gt14=239, death_1_14=155, death_gt30=207,
    am_543=543, am_76=76, am_14=14, am_16=16,
)


def n(x):
    """Format a count; 1-10 -> '<11'."""
    if 1 <= x <= 10:
        return "<11"
    return f"{x:,}"


def check_table(cells):
    """Complementary rule: a group with exactly one hidden cell needs a second hidden cell.
    No published table below has a cell of 1-10, so nothing is hidden; fail loudly if that changes."""
    small = [c for c in cells if 1 <= c <= 10]
    assert not small, f"small cell(s) {small}: apply complementary suppression before publishing"


check_table([C["tr_hl_only"], C["tr_neither"], C["tr_both"], C["tr_nhl"]])
check_table([C["dates_earlier"], C["dates_later"], C["dates_same"]])
check_table([C["opt_a_gt89"], C["opt_b_gt89"], C["opt_diff"]])
check_table([C["mtx_wo_broad"], C["mtx_wo_narrow"], C["mtx_bv_broad"], C["mtx_bv_narrow"],
             C["abvd"], C["avd_broad"], C["avd_narrow"]])
check_table([C["death_ge14"], C["death_gt14"], C["death_1_14"], C["death_gt30"]])
assert C["tr_hl_only"] + C["tr_neither"] + C["tr_both"] + C["tr_nhl"] == C["tr_total"]
assert C["rule_a_demog"] - C["tr_nhl_only"] == C["cohort"]
assert C["dates_earlier"] + C["dates_later"] == C["dates_changed"]

# ---- docx helpers ------------------------------------------------------------
d = docx.Document()
d.styles["Normal"].font.name = "Calibri"
d.styles["Normal"].font.size = Pt(10.5)
PLACEHOLDERS = []


def shade(cell, hexcolor):
    tcPr = cell._tc.get_or_add_tcPr()
    s = OxmlElement("w:shd")
    s.set(qn("w:val"), "clear")
    s.set(qn("w:color"), "auto")
    s.set(qn("w:fill"), hexcolor)
    tcPr.append(s)


def h(text, level=2):
    return d.add_heading(text, level=level)


def para(text, bold=False, italic=False):
    p = d.add_paragraph()
    r = p.add_run(text)
    r.bold = bold
    r.italic = italic
    return p


def bullets(items):
    for t in items:
        if t.startswith(PLACEHOLDER):
            PLACEHOLDERS.append(t)
        d.add_paragraph(t, style="List Bullet")


def table(header, rows):
    t = d.add_table(rows=1, cols=len(header))
    t.style = "Table Grid"
    for i, x in enumerate(header):
        c = t.rows[0].cells[i]
        c.text = ""
        r = c.paragraphs[0].add_run(x)
        r.bold = True
        r.font.color.rgb = RGBColor(255, 255, 255)
        shade(c, BLUE)
    for row in rows:
        cells = t.add_row().cells
        for i, x in enumerate(row):
            cells[i].text = x
    d.add_paragraph()
    return t


def entry(title, location, status, body, source):
    p = d.add_paragraph()
    r = p.add_run(f"[{DATE}] {title}")
    r.bold = True
    r.font.color.rgb = RGBColor.from_string(BLUE)
    para(f"Where: {location}", italic=True)
    q = d.add_paragraph()
    rr = q.add_run(f"Status: {status}")
    rr.bold = True
    if status.startswith(PENDING):
        rr.font.color.rgb = RGBColor.from_string(ORANGE)
    bullets(body)
    para(f"Source: {source}", italic=True)


# ---- front --------------------------------------------------------------------
d.add_heading("Analytic Manual: proposed updates (v3.16)", level=1)
para(f"Proposed insertions for AnalyticManual_2026.11.24. Prepared {DATE}. Nothing in the manual is deleted or "
     "replaced; every entry is appended and dated. Counts come from the Phase 216-219 summaries (HiPerGator runs of "
     f"2026-12-09). Counts of 1-10 are shown as \"<11\". Items marked \"{PENDING}\" are recorded with the counts "
     f"under each option; the team has not decided them. Items marked \"{PLACEHOLDER}\" are listed at the end.")

# ---- Section 0 ----------------------------------------------------------------
h("Section 0. Front Matter")
entry("Date last updated", "Section 0, after 'Date last updated'", "Proposed",
      ["The field reads 9/3/2026 in a file dated 2026.11.24. Append a dated line: 'Date last updated: 2026-12-09 "
       "(v3.16 proposed updates)'. The 9/3/2026 text is kept."],
      "216-01 (front matter finding)")

# ---- Section 2.1 ----------------------------------------------------------------
h("Section 2.1 Current Cohort Definition (Authoritative)")
entry("Cohort total", "Section 2.1 heading '(8420 total)'; append a note below the heading", "Proposed",
      [f"The current cohort is {n(C['cohort'])} patients (v3.15 cohort; equals the current gantt patient count).",
       f"The figure {n(C['am_old_header'])} in the heading was an earlier gantt patient count, not a cohort count. "
       "It stays in the heading as history.",
       f"Link between the two figures: {n(C['rule_a_demog'])} patients meet the two-diagnosis-date rule in the "
       f"extract; {n(C['tr_nhl_only'])} with a tumor registry NHL diagnosis and no HL diagnosis are removed; "
       f"{n(C['rule_a_demog'])} minus {n(C['tr_nhl_only'])} equals {n(C['cohort'])}."],
      "216-01 (AM-R05, close-out)")
entry("Inclusion rule and the tumor registry",
      "Section 2.1 Inclusion Criteria, after 'Two visits with HL diagnosis on two different dates'", "Proposed",
      [f"Every patient in the extract has two or more HL diagnosis dates ({n(C['rule_a_demog'])} of {n(C['demog'])}). "
       "All tumor registry HL patients therefore meet the inclusion rule on diagnosis dates.",
       "The 7-day gap (struck through in the AM) is not part of the cohort rule. A residual 7-day restriction "
       "remains in R/49 (see the Section 4 entry on R/49)."],
      "216-01 (rule A check), 219-01 (DX-03)")
entry("Tumor registry classification: HL x NHL crosstab",
      "Section 2.1 Exclusion Criteria, after 'First look at Tumor Registry table'. Replaces nothing; makes the "
      "'129 F/F' and '11 T/F' text explicit.", "Proposed",
      [f"After classifying histology/behavior code 96573 as HL (code 9657 added to the HL list), patients in the "
       f"tumor registry fall as follows (total {n(C['tr_total'])}):"],
      "217-01 (2026-12-09 run), 219-01")
table(["", "Tumor registry NHL: no", "Tumor registry NHL: yes"],
      [["Tumor registry HL: yes", f"HL only: {n(C['tr_hl_only'])}", f"HL and NHL (both): {n(C['tr_both'])}"],
       ["Tumor registry HL: no", f"Neither HL nor NHL: {n(C['tr_neither'])}", f"NHL only: {n(C['tr_nhl'])}"]])
bullets(["The 'both' patients follow the Final.Decision column of the reviewed file (tr_both_hl_nhl_dx_EMM.xlsx). "
         "The column has three values; the meaning of the NHL value for the cohort is open (Section 3).",
         "A patient with a tumor registry HL diagnosis is not excluded; this is asserted in the cohort code (DX-03).",
         f"{PLACEHOLDER}: patient count per Final.Decision value (printed by R/217; not in the committed summaries)."])
entry("Chemotherapy designation", "Section 2.1 Inclusion Criteria, after the chemo_combos paths", "Proposed",
      ["Chemotherapy designation cannot admit a patient without HL diagnoses. Cohort membership is the diagnosis "
       "rule plus tumor registry HL, minus tumor registry NHL only; chemotherapy designation is not an input "
       "(guard DX-04, passed on the 2026-12-09 run)."],
      "219-01 (DX-04)")
entry("Methotrexate / rituximab exclusion", "Section 2.1 Exclusion Criteria, after the '(543)' line",
      "Proposed (pointer only; counts are in Section 4)",
      [f"The AM counts ({n(C['am_543'])}; {n(C['am_76'])}; {n(C['am_14'])}; {n(C['am_16'])}) are kept. The code's "
       "counts and the conflict with inclusion path 3 are in the Section 4 entry on the methotrexate and "
       "rituximab exclusion."],
      "216-01 (AM-R04)")

# ---- Section 2.2 ----------------------------------------------------------------
h("Section 2.2 Historical Cohort Definitions (Do Not Delete)")
para("One row to append to the historical definitions table:")
table(["Version", "Date", "Changes", "Rationale"],
      [["2026.11.24 (heading: 8420 total)", DATE,
        f"Definition as written in the AM of 2026.11.24: heading total {n(C['am_old_header'])}; two diagnosis "
        "visits on different dates (7-day gap struck through); chemo paths 1-3; exclusion of methotrexate or "
        "rituximab without autoimmune diagnosis; tumor registry checked first. Superseded for counting purposes "
        f"by the v3.15 cohort of {n(C['cohort'])}.",
        f"{n(C['am_old_header'])} was an earlier gantt patient count. Tumor registry HL classification now "
        "includes code 96573; the HL diagnosis date rule and the age rule are in Sections 3 and 4."]])

# ---- Section 3 ------------------------------------------------------------------
h("Section 3. Variable and Phenotype Decision Log")
para(f"Rows to append (columns follow the AM table). Open items are marked {PENDING}; counts are shown for each option.")
hdr = ["Construct", "Initial plan", "Issue identified", "Decision made", "Rationale", "Date", "Affected analyses"]
rows = [
    ["TR histology code 96573", "Code not in the HL list",
     "9657 is not in the ICD-O-3 Hodgkin list used; patients with 96573 were not flagged HL",
     "Classify 96573 as HL (code 9657 added; HL list 13 to 14 codes; NHL list unchanged at 34, unverified)",
     "Hodgkin histology range 9650-9667; code lists now in reference/tr_histology_categories.csv", DATE,
     f"tr_hl_dx, tr_nhl_dx; HL only {n(C['tr_hl_only'])}, neither {n(C['tr_neither'])}, both {n(C['tr_both'])}, "
     f"NHL only {n(C['tr_nhl'])}"],
    ["Confirmed HL diagnosis date", "TR date as default; earliest of TR and diagnosis table, any TR record",
     "The earliest record of any cancer could set the date (AM-R06)",
     "Date = earliest tumor registry date among records with an HL histology code; if none, first HL "
     "diagnosis-code date. Patients with both HL and NHL: HL date. Final.Decision 'Include, but don't use TR "
     "diagnosis date': first HL-code date",
     "Team rule; AM flag 'ensure using HL diagnosis date'", DATE,
     f"first_hl_dx_date; {n(C['dates_changed'])} dates changed ({n(C['dates_earlier'])} earlier, "
     f"{n(C['dates_later'])} later; {n(C['dates_same'])} unchanged)"],
    ["Age and date of birth", f"Age from several date-of-birth sources; masked dates gave raw ages up to {n(C['raw_max_age'])}",
     "1900 mask in DEMOGRAPHIC.BIRTH_DATE; TUMOR_REGISTRY2 BDATE read as a day count",
     "Single DOB source DEMOGRAPHIC.BIRTH_DATE; dob_masked flag; AGE_AT_DIAGNOSIS 200 = above 89, 999 = missing; "
     "no numeric age from a masked date",
     "Data-set cover page masking rules", DATE, "age at diagnosis, age category"],
    [f"{PENDING}: meaning of Final.Decision value 'NHL'", "Counted, never applied",
     "Not stated whether these patients are excluded",
     f"{PENDING}. Option include: cohort {n(C['cohort'])}. Option exclude: the cohort falls by a count of 1-10, "
     "so the exclude total is shown as 'suppressed'",
     "Counts per option only", DATE, "cohort membership of the 'both' patients"],
    [f"{PENDING}: age above 89 at diagnosis (D-AGE-1)",
     "Option a: use valid registry AGE_AT_DIAGNOSIS when present; above 89 only if 200 or no valid age. "
     "Option b: above 89 for every masked DOB",
     "DOB is masked on age at report creation; registry age is masked on age at diagnosis",
     f"{PENDING}. Cohort patients above 89: option a {n(C['opt_a_gt89'])}; option b {n(C['opt_b_gt89'])}; "
     f"category differs for {n(C['opt_diff'])}. Code default is option a behind a switch",
     "Counts per option only", DATE, "age category, any age-adjusted analysis"],
    [f"{PENDING}: registry diagnosis dates before the data window", "Reported, not filtered",
     "Registry dates before 2012-01-01 or before the first encounter",
     f"{PENDING}. Date before 2012-01-01: {n(C['pre_old'])} under the old rule, {n(C['pre_new'])} under the new "
     f"rule. Date before first encounter: {n(C['preenc_old'])} old, {n(C['preenc_new'])} new. All "
     f"{n(C['dates_earlier'])} earlier dates come from DXDATE in TUMOR_REGISTRY2/3",
     "Counts per option only", DATE, "first_hl_dx_date, follow-up start"],
]
table(hdr, rows)

# ---- Section 4 ------------------------------------------------------------------
h("Section 4. Data Cleaning and Harmonization Rules")
para("New domains and corrections, to be appended after the existing domains.", italic=True)

h("Domain: Tumor registry diagnosis classification (new)", level=3)
entry("Tumor registry diagnosis classification", "Section 4, new domain at the end of the domain list", "Proposed",
      ["Observed issues: histology/behavior code 96573 was not classified as HL because 9657 is not in the "
       "ICD-O-3 Hodgkin list used.",
       "Cleaning rules applied: HL and NHL code lists are held in reference/tr_histology_categories.csv (one row "
       f"per 4-digit code; old and new category). HL list {C['hl_codes_old']} to {C['hl_codes_new']} codes (9657 "
       f"added). NHL list {C['nhl_codes']} codes, unchanged and not yet verified against the sitetype file. Flags "
       "tr_hl_dx and tr_nhl_dx are TRUE, FALSE, or NA when the patient is not in the registry.",
       f"Result: HL only {n(C['tr_hl_only'])}; neither {n(C['tr_neither'])}; both {n(C['tr_both'])}; NHL only "
       f"{n(C['tr_nhl'])}.",
       "Patients with both HL and NHL follow the Final.Decision column of the reviewed file. The column has three "
       "values: 'Both'; 'Include, but don't use TR diagnosis date'; 'NHL'.",
       "Unresolved: meaning of the 'NHL' value (Section 3). Other codes in 9650-9667 (for example 9656, 9658, "
       "9660, 9666) are reported with sitetype descriptions but were not added. No cohort decision has been made "
       "for the neither group.",
       f"{PLACEHOLDER}: number of range codes proposed as HL, and the frequency of mapped diagnoses for the "
       "neither group (R/217 output)."],
      "217-01, 219-01")

h("Domain: Age and date of birth masking (new)", level=3)
entry("Age and date of birth masking", "Section 4, new domain at the end of the domain list", "Proposed",
      ["Source: DEMOGRAPHIC.BIRTH_DATE is the single source of date of birth for every derived age. Tumor "
       "registry date-of-birth fields are not used.",
       "Masking: DEMOGRAPHIC.BIRTH_DATE is set to 01JAN1900 when the person is above 89 at report creation. "
       f"{n(C['demog_masked'])} masked dates reproduced in DEMOGRAPHIC ({n(C['demog'])} patients); "
       f"{n(C['cohort_masked'])} of them are in the cohort.",
       "Registry AGE_AT_DIAGNOSIS: 200 means above 89; 999 (TUMOR_REGISTRY3) means missing. Neither value is used "
       "as a number. A categorical age variable carries an '>89' level, and an assertion checks that no derived "
       "age exceeds 89 as a number.",
       f"Two causes of implausible ages: (1) the 1900 mask (raw maximum age {n(C['raw_max_age'])} among cohort "
       f"patients); (2) TUMOR_REGISTRY2 BDATE holds a birth year that was read as a spreadsheet day count (all "
       f"{n(C['tr2_rows'])} rows stored as year 1905; the day count from 1899-12-30 equals the DEMOGRAPHIC birth "
       f"year in {n(C['tr2_match'])} of {n(C['tr2_match_den'])} rows with an unmasked DEMOGRAPHIC date). An "
       f"earlier result of {n(C['tr2_art_n'])} of {n(C['tr2_art_den'])} TUMOR_REGISTRY2 patients aged above 89 "
       "from that field is an artifact.",
       "Limitation: where the birth date is masked and no valid registry age exists, 'above 89 at diagnosis' is an "
       "assumption, because the mask is based on age at report creation, not age at diagnosis.",
       f"{PENDING}: option a or b (Section 3). Delivered outputs are unchanged until the age code is wired in; "
       "some exports still set masked ages to 90.",
       "Follow-up (not done): keep TR2/TR3 BDATE as text at ingest (R/utils/utils_dates.R 114-119; R/01 515-521) "
       "and rebuild DuckDB on HiPerGator."],
      "218-01, 218-02, 218-03")

h("Domain: Cancer Diagnosis Date (append to existing domain)", level=3)
entry("Cancer Diagnosis Date: rule as coded",
      "Section 4, Domain: Cancer Diagnosis Date, under 'Cleaning Rules Applied'", "Proposed",
      ["Rule as now coded (R/47; helper R/utils/utils_hl_dx_date.R): the diagnosis date is the earliest tumor "
       "registry date among records with an HL histology code (TR1 DATE_OF_DIAGNOSIS, else TR2/TR3 DXDATE; "
       "placeholder dates dropped). If there is none, the first HL diagnosis-code date (DX_DATE, else "
       "ADMIT_DATE). The earliest record of any cancer is no longer used. This answers the AM flag 'ensure using "
       "HL diagnosis date'.",
       f"Old versus new rule: {n(C['dates_changed'])} dates changed; {n(C['dates_earlier'])} earlier, "
       f"{n(C['dates_later'])} later; {n(C['dates_same'])} unchanged. All {n(C['dates_earlier'])} earlier dates "
       "come from DXDATE in TUMOR_REGISTRY2/3, which the old rule did not read.",
       f"Date before 2012-01-01: old rule {n(C['pre_old'])}; new rule {n(C['pre_new'])}.",
       f"Date before the patient's first encounter: old rule {n(C['preenc_old'])}; new rule {n(C['preenc_new'])}.",
       f"Unresolved: {PENDING}, registry dates before the data window (Section 3). Dates are reported only; none "
       "was changed or removed."],
      "219-01 (fix rounds 1 and 2)")

h("Corrections found in the rule audit (one entry per rule)", level=3)
entry("Insurance hierarchy (AM-R12)",
      "Section 4, Domain: Insurance, under 'Unresolved Issues' ('Gerard to confirm code matches this')",
      "Differs from AM; team to align AM or code",
      ["Matches: codes 93 and 14 and FLM source map to Medicaid; same-day scope per patient and admit date.",
       "Differs: self-pay (code 81) is its own tier, not merged with Uninsured; the code has an 'Other "
       "government' tier that the AM does not list (8 tiers in code); Tricare is Private for code 311 only, and "
       "other 3xx codes go to Other government by prefix."],
      "216-01 (follow-up, AM-R12)")
entry("ADI fallback (AM-R13)", "Section 4, Domain: ADI, under 'Cleaning Rules Applied'",
      "Differs from AM; team decision",
      ["Patient ZIP9 by date (temporally closest) matches the AM.",
       "The ZIP5 fallback is the unweighted median over Atlas ZIP+4 ranks (R/118), not population-weighted. Two "
       "further tiers (modal ZIP+4 and centroid) are not in the AM. No comparison of encounter ZIP5 with the "
       "ZIP9-derived ZIP5, and no non-matching-ZIP5 rule, was found in code."],
      "216-01 (follow-up, AM-R13)")
entry("Distance fallback tiers (AM-R19)", "Section 4, Domain: Distance, under 'Cleaning Rules Applied'",
      "Differs from AM (fallback only)",
      ["Matches: zipcodeR distance on ZIP5 (from ZIP9), patient ZIP nearest in time, 100-mile cutoff. This answers "
       "the AM flag 'Confirm with Gerard': the code uses 100 miles.",
       "Differs: R/122 adds tier 2 (HRSA crosswalk, then zipcodeR) and tier 3 (haversine on gazetteer centroids) "
       "for ZIPs not in the zipcodeR database. The AM does not mention them. A distance versus CBC analysis "
       "exists (R/165, R/179) although the AM lists it as open."],
      "216-01 (follow-up, AM-R19)")
entry("Death rule (AM-R17)", "Section 4, Domain: Death, under 'Cleaning Rules Applied'",
      "Differs from AM; team to pick the reading",
      ["AM: ignore a death date that is 14 days before the last treatment encounter. Code: ignore a death date "
       "when any recorded activity is more than 30 days after it; the basis is last observed activity, not last "
       "treatment encounter. Cause of death is not used.",
       f"Cohort patients with a death record: {n(C['death_n'])}. Activity after the death date, by gap: at least "
       f"14 days {n(C['death_ge14'])}; more than 14 days {n(C['death_gt14'])}; 1 to 14 days "
       f"{n(C['death_1_14'])}; more than 30 days (code) {n(C['death_gt30'])}."],
      "216-01 (AM-R17)")
entry("7-day span still applied in R/49 (AM-R01)", "Section 4, Domain: Cancer Diagnosis (or a 2.1 note)",
      "Differs from AM; team to decide",
      [f"The cohort rule has no 7-day gap. R/49 still restricts the cancer-summary V2 population to HL patients "
       f"with a 7-day span: {n(C['span7'])} patients, against {n(C['rule_a_demog'])} meeting the two-date rule. "
       "Cohort membership is not affected."],
      "216-01 (AM-R01)")
entry("Methotrexate and rituximab exclusion (AM-R04)", "Section 4 (and 2.1 Exclusion), under 'Unresolved Issues'",
      "AM ambiguous; team decision",
      ["The exclusion ('remove all') conflicts with inclusion path 3 (keeps those with brentuximab). In code, "
       "immune_flag marks patients with methotrexate or rituximab WITH a qualifying autoimmune diagnosis and "
       "never filters (2026-11-12 decision); the AM's population (WITHOUT) is not a column in the gantt.",
       f"Code counts, gantt scope, without autoimmune diagnosis (broad / narrow diagnosis list): "
       f"{n(C['mtx_wo_broad'])} / {n(C['mtx_wo_narrow'])}; of these with brentuximab {n(C['mtx_bv_broad'])} / "
       f"{n(C['mtx_bv_narrow'])}; ABVD {n(C['abvd'])}; AVD {n(C['avd_broad'])} / {n(C['avd_narrow'])}. AM "
       f"counts: {n(C['am_543'])}; {n(C['am_76'])}; {n(C['am_14'])}; {n(C['am_16'])}.",
       f"Reading 1, remove all: {n(C['mtx_wo_broad'])} (broad) or {n(C['mtx_wo_narrow'])} (narrow) would be "
       f"removed. Reading 2, keep those with brentuximab: {n(C['mtx_wo_broad'] - C['mtx_bv_broad'])} or "
       f"{n(C['mtx_wo_narrow'] - C['mtx_bv_narrow'])} would be removed (difference of the counts above). "
       "Reading 3, flag only (current code): none removed.",
       f"{PLACEHOLDER}: cohort-level counts under each reading (not in the committed summaries)."],
      "216-01 (AM-R04, close-out)")

# ---- end: placeholder list ------------------------------------------------------
h("Placeholders and pending items")
para("Placeholders (results not yet in the repository):")
for p in PLACEHOLDERS:
    d.add_paragraph(p.replace(PLACEHOLDER + ": ", ""), style="List Bullet")
para("Pending team decisions (recorded in Section 3): NHL Final.Decision meaning; above-89 option a or b; "
     "registry dates before the data window.")

os.makedirs(os.path.dirname(OUT), exist_ok=True)
d.save(OUT)
print("wrote", OUT, "placeholders:", len(PLACEHOLDERS))
