# Agentic workflows

Two Dynatrace workflows run the [security-ops-triage](../dynatrace-skills/) skill on their own and
post the answer as a comment on the Davis problem, so whoever opens the problem already has it.

| Workflow | Fires on | Answers | Comment starts with |
|---|---|---|---|
| [security-triage-on-problem.yaml](security-triage-on-problem.yaml) (A) | A Davis problem in a `security-demo*` namespace (error, availability, slowdown, resource, custom) | Does the SecOps team need to be engaged? | **SecOps: ENGAGE / CHECK / NOT NEEDED** |
| [app-impact-on-detection.yaml](app-impact-on-detection.yaml) (B) | A "CrowdStrike detection on {host}" problem from the [detector](../alerting/crowdstrike-detection-detector.yaml) | Is there application impact where the detection was found? | **App impact: YES / NO / UNVERIFIED** |

Each has a copy with an error path, for troubleshooting rather than the demo:
[security-triage-on-problem-with-error-handling.yaml](security-triage-on-problem-with-error-handling.yaml) and
[app-impact-on-detection-with-error-handling.yaml](app-impact-on-detection-with-error-handling.yaml).
Their triggers are off; run one by hand on a problem (`dtctl exec workflow <id> --input '{"problem_id":"P-12345"}'`)
when the demo version left only the "running" comment.

The CrowdStrike extension only writes findings to `security.events`; it does not open a problem. The
anomaly detector in [../alerting/](../alerting/) turns each High or Critical detection on the `aks-`
nodes into a Davis problem (one series per node and container), which is what Workflow B triggers on
and annotates.

## How a run works

1. `context` (JavaScript) finds the problem (the trigger event, or the `problem_id` input for a
   manual run), the Davis events behind it (host and container of a detection), and loads the
   skill's SKILL.md and references live from the Knowledge Base.
2. `progress_msg` posts a "running" comment.
3. `findings` (JavaScript) waits for the findings to arrive (Workflow A 3 minutes, because findings
   reach Dynatrace about 3 minutes after the activity; Workflow B 1 minute), then lists the
   CrowdStrike findings in the problem window.
4. `triage` (Prompt agentic AI, Dynatrace MCP tools) follows the skill in "Workflow mode", with that
   list as the only CrowdStrike evidence.
5. `report` replaces the comment with the answer. In the demo versions, if the AI step fails or
   returns nothing, the "running" comment stays. In the *-with-error-handling* copies,
   `error_annotation` posts the reason instead and the run ends in ERROR.

All comments of a run share one annotation ID, so the comment updates in place.

Notes:

- The `context` step retries the problem lookup for up to 2 minutes, because a just-opened problem
  is not in Grail yet when the trigger fires. It also works out the problem's time window (start
  minus 10 minutes to end).
- The `findings` step waits for CrowdStrike findings to arrive (3 minutes in A, 1 in B), then lists
  the findings in that window: on the problem's namespaces (A) or the detection's container (B). The
  prompt passes that list and tells the AI not to query `security.events` itself, so it cannot pick
  up older findings from an earlier demo run. Findings carry only the node name, so `container_id`
  is resolved to namespace and pod through Smartscape. "none" means no activity: a degrade problem
  then gets SecOps: NOT NEEDED.
- The AI service sometimes refuses a run on security content ("I can't respond to this request").
  `triage` retries twice, and its instructions keep raw command lines out of the answer.
- The AI step needs the tenant to be entitled to AI in workflows; without it the step fails with
  "AI API and workflow access requires DPS subscription".
- **Skill loading is a workaround.** The Prompt agentic AI step cannot select a custom skill yet,
  so `context` reads the skill files from the Knowledge Base and passes them as *Additional
  context*. When the step offers custom skills, select `security-ops-triage` there, clear
  *Additional context*, and drop the skill loading from `context`. Keep the rest of `context`:
  it still finds the problem, hosts, containers and time window.

## Set up

1. **Skill:** upload the current `security-ops-triage.zip` ([dynatrace-skills/README.md](../dynatrace-skills/README.md)).
   The workflows read the skill from the Knowledge Base on every run, so a re-upload takes effect at once.
2. **Detector:** `dtctl create anomaly-detector -f alerting/crowdstrike-detection-detector.yaml`.
   Detectors run as a service user; set `executionSettings.actor` to yours. That service user's
   policy must allow Grail reads, not only settings, or the detector shows **Failure** (or stays
   **Pending**) and never opens a problem:

   ```
   ALLOW storage:buckets:read;
   ALLOW storage:security.events:read;
   ALLOW storage:events:read;
   ALLOW storage:metrics:read;
   ALLOW storage:system:read;
   ALLOW davis:analyzers:read, davis:analyzers:execute;
   ```
3. **Workflows:** `dtctl create workflow -f workflows/<file>.yaml` (delete the `id:` line first on a new
   tenant). They are created with the trigger off.
4. **Authorization (once per actor, UI only):** in **Workflows**, open **Settings > Authorization
   settings** and allow at least: `storage:events:read`, `storage:security.events:read`,
   `storage:spans:read`, `storage:logs:read`, `storage:metrics:read`, `storage:entities:read`,
   `storage:smartscape:read`, `storage:buckets:read`, `document:documents:read`,
   `davis-copilot:conversations:execute`, `ai:operator:execute`, `mcp-gateway:servers:read`,
   `mcp-gateway:servers:invoke`, `app-engine:apps:run`, `app-engine:functions:run`,
   `automation:workflows:read`, and the problems app's annotation (event write) permission. Without
   it the first task fails with "Could not run workflow task on behalf of ...".
   The workflows run as their owner; set a service user as the actor before sharing the demo.

## Test

Run a workflow by hand on an existing problem, with the trigger still off:

```
dtctl exec workflow <id> --input '{"problem_id":"P-12345"}' --no-wait
dtctl get wfe <execution-id>            # state, and stateInfo on error
```

Then turn the triggers on in the Workflows app (or set `isActive: true` and `dtctl apply -f`) and run
the scenarios:

| Scenario | Expected comment |
|---|---|
| `./demo.sh drift` (Alert, no impact) | B: **App impact: NO**. Problem about 4 to 6 minutes after the run |
| `./demo.sh attack` | A on the shop-api problem: **SecOps: ENGAGE**; B on the detection: **App impact: YES** |
| `./demo.sh outage` | A: **SecOps: CHECK** (App Sec to check; no High detection, so B does not fire) |
| `./demo.sh degrade` | A: **SecOps: NOT NEEDED** |

Each run costs AI units. Both workflows are capped at 10 runs an hour.
