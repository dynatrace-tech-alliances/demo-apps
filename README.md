# Demo Apps

Setup guides for demo applications used to showcase Dynatrace monitoring.

> These guides are not officially supported by Dynatrace.

## Guides

- [AstroShop overview](astroshop/README.md) — OpenTelemetry Astronomy Shop demo on managed Kubernetes, with Dynatrace platform observability and OTLP export. It explains how the EKS and AKS guides differ.
  - [AstroShop on EKS](astroshop/eks/README.md) — Amazon EKS with ALB ingress, Route 53 DNS and ACM TLS
  - [AstroShop on AKS](astroshop/aks/README.md) — Azure AKS behind an Azure Standard Load Balancer, restricted to allowed source IPs (HTTP)
  - [CrowdStrike Falcon on AstroShop AKS](astroshop/aks/crowdstrike/README.md) — Falcon sensor, admission controller and image assessment for the AKS cluster
- [CrowdStrike shop demo](crowdstrike-shop-demo/README.md) — small instrumented shop with scripted scenarios (alert with no impact, app degradation, disguised attack), dashboards and Dynatrace Assist triage skill; works on any Kubernetes cluster with the Falcon sensor
- [EasyTrade on Docker](easytrade/EASYTRADE-DOCKER.md) — EasyTrade stock trading demo deployed via Docker Compose on a VM with Dynatrace OneAgent
