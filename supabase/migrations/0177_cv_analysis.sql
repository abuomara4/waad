-- 0177: CV analysis (ATS-style, owner's request): each job opening keeps the requirements its CVs are measured against, and each
-- candidate keeps the result of the last analysis. The CV is read and scored on the device (app/src/cvmatch.js); only the outcome is
-- stored here — the score, which requirements were met or missing with a short line of evidence, what was left out as not related
-- to the job, and when. Name, age, gender, nationality, marital status and photo never enter the score; nothing is rejected
-- automatically (the stage stays HR's decision). Read and written under the existing candidate / opening policies (HR, hr_recruit).
alter table public.job_openings add column if not exists cv_reqs jsonb check (cv_reqs is null or jsonb_typeof(cv_reqs) = 'object');
alter table public.candidates add column if not exists cv_score smallint check (cv_score is null or cv_score between 0 and 100);
alter table public.candidates add column if not exists cv_match jsonb check (cv_match is null or jsonb_typeof(cv_match) = 'object');
alter table public.candidates add column if not exists cv_at timestamptz;
-- a candidate sent from the public careers page cannot set its own score: the anonymous apply function inserts named columns only,
-- and these columns are never accepted from it (careers_apply is unchanged)
