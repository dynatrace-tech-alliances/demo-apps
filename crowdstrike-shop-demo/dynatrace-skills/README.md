# Dynatrace Knowledge Base skills

Skill files for Dynatrace Assist (Knowledge Base). They triage a security finding or an application
issue on Kubernetes using the CrowdStrike findings that the CrowdStrike extension ingests into
`security.events`. They are the Dynatrace-side version of the local Claude Code triage skills (not part of this repo).
The skill works on any Kubernetes cluster; the example prompts and names (`shop-api`, `security-demo`)
come from the [shop demo](../README.md) one level up.

## What is here

    security-ops-triage/
      SKILL.md                    main instructions: rules, workflow, inline pod lookup
      references/
        security-findings.md      CrowdStrike fields, finding-to-pod query, what is not ingested
        evidence-rules.md         when a finding counts as the cause
        output-format.md          answer shape, severity wording, links
    build-zip.sh                  builds the zip and fills in the tenant URL for the links
    security-ops-triage.zip       built locally for upload (gitignored, not committed)

## Add it to Dynatrace (manual, in the UI)

dtctl cannot create or update these (it stores a parsed file, not raw text), so use the UI.
You need document read and write permission.

**Option 1: zip upload (fastest).**
1. Build the zip (also rebuild it after any edit). The skill's links must be full URLs, because Assist
   opens relative links inside its own frame, where they break. The script fills the
   `__DT_TENANT_URL__` placeholder in a temporary copy and puts `SKILL.md` and `references/` at the
   root of the zip:

       ./build-zip.sh https://<environment-id>.apps.dynatrace.com
       ./build-zip.sh              # or: use the environment of the current dtctl context

2. In **Knowledge Base**, add a custom skill by uploading `security-ops-triage.zip`. The skill name comes from `name:` in SKILL.md and the references are
created from the `references/` folder. Reopen the skill and check the three references are listed.
If a skill named `security-ops-triage` already exists, delete it first (or paste instead, option 2).

**Option 2: paste.**
When you paste `references/output-format.md`, replace every `__DT_TENANT_URL__` with your tenant URL
(for example `https://abc12345.apps.dynatrace.com`).

1. Add a custom skill and replace the template with the whole of `security-ops-triage/SKILL.md`.
   Do not change `name: security-ops-triage`; it cannot be changed later. Save.
2. **Add reference > Write** for each file in `references/`. Name it exactly like the file (for
   example `evidence-rules.md`), paste the content, save. SKILL.md links to them as
   `references/<file>.md`, so the names must match.
3. Reopen SKILL.md and check each reference is linked. A reference is only read when SKILL.md links it.

## Test it

Start a **new** Assist conversation for every test (Assist reuses an earlier answer inside one
conversation) and ask:

- `triage security finding on namespace security-demo`
- `is there a security cause for the failing shop-client service`
- `triage P-<a problem id>`
- `what is wrong on cluster <cluster name>`

Check that the "Read" box lists `SKILL.md` and the references it needed, that the DQL ran, and
that the answer follows the three-headline shape.

## Change it later

Edit the files here, then paste the changed file into the Knowledge Base the same way. To compare
what is live with what is here (read only):

    dtctl get documents --type ai-agent-resource -o json
    dtctl get document <id> -o json        # the "content" field is the live text

## Things to know

- Custom skills are visible to everyone in the environment. Besides Dynatrace Assist, the
  Workflows "Prompt agentic AI" step can load them (see [../workflows/](../workflows/)); the
  prompt then says "Workflow mode" so the skill answers without a menu or questions.
- Only CrowdStrike endpoint detections are ingested, about 3 minutes after the event. Next-Gen SIEM
  alerts and raw sensor events are not in Dynatrace.
- The link from a finding to a pod uses the container ID, so it works for pods that already ended.
