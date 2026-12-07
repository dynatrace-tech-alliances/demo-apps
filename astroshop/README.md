# OpenTelemetry Demo on Kubernetes (EKS and AKS)

Deploy the [OpenTelemetry Astroshop Demo App](https://opentelemetry.io/docs/demo/kubernetes-deployment/) to a managed Kubernetes cluster and monitor it with Dynatrace. The public entry point is `frontend-proxy`; it serves the store, `/feature`, `/grafana/`, `/jaeger/ui/`, and `/otlp-http/`.

These guides implement the relevant Kubernetes-deployment steps from the OpenTelemetry Demo documentation, adapted for each cloud. The source chart does not support in-place upgrades: uninstall and reinstall when changing the chart version.

Dynatrace monitoring has two layers, the same on both clouds:

* **Platform Observability**: the Dynatrace Kubernetes wizard installs the Dynatrace Operator and a DynaKube for cluster, node, pod, and workload monitoring.
* **The Astroshop built-in OpenTelemetry collector**: configured in the values template, it sends the app's traces, metrics, and logs to Dynatrace over OTLP.

## Pick a guide

| Folder | Cluster | Public access |
|---|---|---|
| [eks/](eks/README.md) | Amazon EKS | Application Load Balancer, Route 53 DNS, ACM TLS |
| [aks/](aks/README.md) | Azure AKS | Azure Standard Load Balancer with an Azure-provided `cloudapp.azure.com` name, restricted to allowed source IPs (HTTP) |

Each folder holds its own guide, cluster script, and `otel-demo-values.yaml.template`. The two templates are separate copies: a change to the shared collector or Grail-tag settings must be made in both.

Run the commands of a guide from that guide's folder. Its `.env` file and generated files live there.

## Shared files

* [primary-tags-notebook.json](primary-tags-notebook.json): Dynatrace notebook to review the primary Grail tags. Both guides link to it.
