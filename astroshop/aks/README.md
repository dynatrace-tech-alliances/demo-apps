# Astroshop on Azure AKS

See the [Astroshop overview](../README.md) for what the demo is and how the EKS and AKS guides differ. This guide creates an AKS cluster and exposes `frontend-proxy` through an Azure Standard Load Balancer that only accepts connections from an allowed list of source IPs (for example the corporate VPN egress addresses). Azure supplies the public name (`<label>.<region>.cloudapp.azure.com`), so no DNS zone or certificate is needed.

All commands in this guide are run from the `astroshop/aks/` directory. The `.env` file and all generated files live there.

**What to expect from this access model**

* The load balancer is layer 4 and serves **plain HTTP** on port 80: browsers show "Not secure" and traffic is not encrypted. That is acceptable for synthetic demo data behind an IP allowlist. Do not put anything sensitive through it.
* Anyone outside the allowed IPs gets a connection timeout, not a login page.
* Anyone inside the allowed IPs can use every path, including `/feature` (feature flags), with no login.

## 1. Prerequisites

The application requires Kubernetes 1.24+ and 6 GiB of available memory. By default this guide creates three `Standard_D4s_v5` nodes (4 vCPU, 16 GiB each), leaving room for Kubernetes and the Dynatrace ActiveGate (6 GiB request). The size and count are the `NODE_VM_SIZE` and `NODE_COUNT` values in `.env` (step 2); the checks below use the default size, so substitute yours if you change it.

Install and authenticate these tools before starting:

```sh
az version
kubectl version --client
helm version
az login
az account show
```

Check that Azure can create the node size in your region. The commands use `eastus` and `Standard_D4s_v5`; replace them with your region and node size.

First make sure the resource providers AKS uses are registered. If they are not, the quota command below returns nothing, which looks like "no quota" but means "no data":

```sh
for p in Microsoft.Compute Microsoft.ContainerService Microsoft.Network Microsoft.Storage; do
  echo -n "$p: "; az provider show -n "$p" --query registrationState -o tsv
done
```

If any shows `NotRegistered`, register it with `az provider register --namespace <name>` (needs Contributor on the subscription) and wait until it shows `Registered`.

Check that the size is offered and unrestricted. Expect `Restricted` to be `0`; the output also shows the quota family and vCPUs per node:

```sh
az vm list-skus --location eastus --size Standard_D4s_v5 \
  --query "[].{size:name, family:family, vcpus:capabilities[?name=='vCPUs']|[0].value, restricted:length(restrictions)}" \
  --output table
```

Check the quota for that family. Usage is listed by VM family, not by size, so use the `family` value from the previous command (`standardDSv5Family` for `Standard_D4s_v5`). `used` plus the vCPUs this guide needs (`NODE_COUNT` x vCPUs per node, 12 by default) must stay under `limit`:

```sh
az vm list-usage --location eastus \
  --query "[?name.value=='standardDSv5Family'].{family:name.value, used:currentValue, limit:limit}" \
  --output table
```

A different size uses a different family: for example `Standard_D8ds_v5` uses `standardDDSv5Family`. The usage list also has a total regional `cores` limit.

## 2. Set ENV file values

Copy the committed [env.template](env.template) to `.env` and set the values for your deployment. `.env` is gitignored, so real values never get committed; `env.template` keeps generic placeholders.

```sh
cp env.template .env
```

The values are:

| Variable | Meaning |
|---|---|
| `AZURE_SUBSCRIPTION_ID` | From `az account show --query id --output tsv` |
| `AZURE_LOCATION` | Azure region, for example `eastus` |
| `NODE_VM_SIZE`, `NODE_COUNT` | AKS node size and count. Default `Standard_D4s_v5` x 3. If you change the size, re-run the step 1 checks for it. |
| `RESOURCE_GROUP`, `CLUSTER_NAME` | Your names. Deleting the resource group removes everything this guide creates. |
| `DNS_LABEL` | Unique within the region; the demo is reached at `<label>.<region>.cloudapp.azure.com` |
| `ALLOWED_CIDRS` | Comma-separated source IPs allowed to reach the demo, for example `203.0.113.10/32,198.51.100.7/32` |
| `DT_ENDPOINT`, `DT_API_TOKEN` | OpenTelemetry Collector exporter endpoint and token |
| `DT_OPERATOR_TOKEN`, `DT_DATA_INGEST_TOKEN` | Dynatrace Operator tokens from the wizard in step 5 |

`create-aks-cluster.sh` and `verify-aks.sh` first check that `.env` exists and that the values they need are set and are not the unedited template placeholders. `create-aks-cluster.sh` needs only the Azure, DNS, CIDR, and node size and count values; `verify-aks.sh` needs the same except the node size. The `DT_*` values are used only by the commands in this guide that create the Kubernetes secrets (steps 5 and 6), so `verify-aks.sh` does not require them.

NOTE:
* `DT_API_TOKEN` requires the **openTelemetryTrace.ingest**, **metrics.ingest**, and **logs.ingest** scopes. See [Dynatrace OTLP export authentication](https://docs.dynatrace.com/docs/shortlink/otel-getstarted-otlpexport#authentication-export-to-activegate) for how to create the token.
* `DT_OPERATOR_TOKEN` and `DT_DATA_INGEST_TOKEN` are generated by the Dynatrace **Kubernetes** wizard in step 5. They go into a Kubernetes secret, never into `dynakube.yaml`.
* `ALLOWED_CIDRS`: use the egress IPs of the networks that should have access. For the Dynatrace VPN, take them from the internal "External IP addresses by site" page (the "MFA GP VPN" section lists them per gateway). Users who connect through a gateway that is not in the list are blocked. Do not commit these values; `.env` is gitignored. To find the address you currently appear from: `curl https://api.ipify.org`.
* `DNS_LABEL` must be unique within the Azure region. `create-aks-cluster.sh` checks this first and stops if the name is taken; if you skip that script and the label is taken, the Service stays `<pending>` with an event error in step 6.

## 3. Create AKS Cluster

```sh
./create-aks-cluster.sh
```

The script first checks that the public hostname (`<DNS_LABEL>.<AZURE_LOCATION>.cloudapp.azure.com`) is free and stops before creating anything if it is already in use; in that case choose another `DNS_LABEL` in `.env`. Then it creates the resource group, creates the cluster with the Azure Disk CSI driver and the default `managed-csi` StorageClass included, and merges the credentials into your kubeconfig. It ends by printing the public hostname the demo will use (`<DNS_LABEL>.<AZURE_LOCATION>.cloudapp.azure.com`), so you can check it before continuing.

Verify the cluster and nodes:

```sh
az aks show \
  --resource-group "$RESOURCE_GROUP" \
  --name "$CLUSTER_NAME" \
  --query provisioningState \
  --output tsv

kubectl config current-context
kubectl get nodes
kubectl get pods -A
```

Expect `Succeeded` and `NODE_COUNT` nodes (three by default) in `Ready` state.

## 4. Check storage

AKS needs no storage driver install. The Dynatrace ActiveGate requires a PersistentVolume, so confirm a default StorageClass exists:

```sh
kubectl get storageclass
```

Expect a class marked `(default)`, normally `managed-csi`.

## 5. Connect Dynatrace to the AKS Cluster

Connect Dynatrace to the cluster for platform-level observability (nodes, pods, workloads). Follow the Dynatrace UI wizard; it generates the exact commands for your environment.

1. In Dynatrace, open the search and search for **Kubernetes**
2. Click **Add cluster**
3. Under deployment type select **Platform Observability**
4. Under cloud provider select **AKS**
5. Follow the on-screen steps. The wizard generates a `helm install` command for the operator and a `dynakube.yaml` manifest for the DynaKube CR
6. Apply the edited `dynakube.yaml`:

   ```sh
   kubectl apply -f dynakube.yaml
   ```

7. Verify the cluster appears in **Kubernetes** with nodes and workloads reporting.

The wizard-generated DynaKube can also enable log monitoring and KSPM; check the generated YAML. The ActiveGate requests 6 GiB of memory; if its pod stays `Pending`, check the node capacity with `kubectl describe pod -n dynatrace`.

See [Dynatrace Platform Observability for Kubernetes](https://docs.dynatrace.com/docs/ingest-from/setup-on-k8s/deployment/platform-observability) for reference.

## 6. Configure and install the OpenTelemetry Demo

There is no ingress. `frontend-proxy` keeps its normal in-cluster Service (`ClusterIP`, port 8080; the load generator calls `http://frontend-proxy:8080`), and a second Service, `frontend-proxy-public`, puts an Azure load balancer in front of it on **port 80**. The public Service comes from the committed [frontend-proxy-public-service.yaml.template](frontend-proxy-public-service.yaml.template) and is applied after the Helm install. Two Azure annotations on it do the rest:

* `service.beta.kubernetes.io/azure-dns-label-name` gives the public IP the `<label>.<region>.cloudapp.azure.com` name.
* `service.beta.kubernetes.io/azure-allowed-ip-ranges` makes Azure allow inbound traffic only from the listed source IPs (the `ALLOWED_CIDRS` value).

Port 80 is used because some VPN gateways reset connections to non-standard ports such as 8080 or 8888 (seen on the Dynatrace VPN: the connection opens and is reset when the request is sent), while port 80 works.

`PUBLIC_OTEL_EXPORTER_OTLP_TRACES_ENDPOINT` must be the public URL because browser JavaScript cannot reach cluster-internal DNS; spans go to `/otlp-http/v1/traces` on the public address, where `frontend-proxy` forwards them to the collector ([Kubernetes deployment docs](https://opentelemetry.io/docs/demo/kubernetes-deployment/)). It is `http://` with no port (port 80).

NOTE: `otel-demo-values.yaml.template` is committed alongside this guide. It is a copy of the [EKS template](../eks/otel-demo-values.yaml.template) with the ingress block removed; the public load balancer is the separate Service above. The collector exporter and pipeline config follows the [Dynatrace OTel collector configuration guide](https://docs.dynatrace.com/docs/ingest-from/opentelemetry/collector/configuration), and the `k8sattributes` enrichment follows the [Dynatrace K8s enrichment guide](https://docs.dynatrace.com/docs/ingest-from/opentelemetry/collector/use-cases/kubernetes/k8s-enrich). Edit the template directly when any of those change, then re-run the substitution below. A change to the shared collector or tag settings must also be made in the EKS copy.

### Make namespace and secret with credentials

The namespace is created before the secret so the collector can read credentials at pod startup; the API token is never written to the values file or image.

```sh
set -a
source .env
set +a

kubectl create namespace otel-demo

# Dynatrace primary tags/fields, picked up by the collector's k8sattributes processor
kubectl annotate namespace otel-demo --overwrite \
  metadata.dynatrace.com/primary_tags.app="Open Telemetry Demo" \
  metadata.dynatrace.com/dt.security_context=public_facing \
  metadata.dynatrace.com/dt.cost.costcenter=it_services \
  metadata.dynatrace.com/dt.cost.product=astroshop

kubectl create secret generic dynatrace-otelcol-dt-api-credentials \
  --namespace otel-demo \
  --from-literal=DT_ENDPOINT="${DT_ENDPOINT}" \
  --from-literal=DT_API_TOKEN="${DT_API_TOKEN}" \
  --from-literal=CLUSTER_NAME="${CLUSTER_NAME}"
```

### Generate otel-demo-values and the public Service

Generate `otel-demo-values.yaml` and `frontend-proxy-public-service.yaml` from the committed templates by substituting the deployment-specific values:

```sh
set -a
source .env
set +a

export DEMO_DOMAIN_NAME="${DNS_LABEL}.${AZURE_LOCATION}.cloudapp.azure.com"

sed \
  -e "s|DEMO_DOMAIN_NAME_PLACEHOLDER|${DEMO_DOMAIN_NAME}|g" \
  otel-demo-values.yaml.template > otel-demo-values.yaml

sed \
  -e "s|DNS_LABEL_PLACEHOLDER|${DNS_LABEL}|g" \
  -e "s|ALLOWED_CIDRS_PLACEHOLDER|${ALLOWED_CIDRS}|g" \
  frontend-proxy-public-service.yaml.template > frontend-proxy-public-service.yaml
```

Verify the substitutions look correct before installing:

```sh
grep -E "otlp-http" otel-demo-values.yaml
grep -E "azure-" frontend-proxy-public-service.yaml
```

### Install Astroshop

```sh
helm repo add open-telemetry https://open-telemetry.github.io/opentelemetry-helm-charts
helm repo update

helm install otel-demo open-telemetry/opentelemetry-demo \
  --namespace otel-demo \
  --create-namespace \
  --values otel-demo-values.yaml

kubectl apply -f frontend-proxy-public-service.yaml

kubectl -n otel-demo get pods
kubectl -n otel-demo get svc frontend-proxy-public
```

Wait until every demo pod is ready and the Service has an external IP:

```sh
kubectl -n otel-demo wait --for=condition=Ready pods --all --timeout=15m
kubectl -n otel-demo get svc frontend-proxy-public -w
```

### Troubleshooting

If any `otel-collector-agent` pod shows `CreateContainerConfigError`, the secret is missing a key (run `kubectl -n otel-demo describe pod -l app=otel-collector-agent` to confirm). Recreate the secret and restart the DaemonSet:

```sh
kubectl -n otel-demo delete secret dynatrace-otelcol-dt-api-credentials

kubectl create secret generic dynatrace-otelcol-dt-api-credentials \
  --namespace otel-demo \
  --from-literal=DT_ENDPOINT="${DT_ENDPOINT}" \
  --from-literal=DT_API_TOKEN="${DT_API_TOKEN}" \
  --from-literal=CLUSTER_NAME="${CLUSTER_NAME}"

kubectl -n otel-demo rollout restart daemonset/otel-collector-agent
kubectl -n otel-demo rollout status daemonset/otel-collector-agent
```

If the `frontend-proxy-public` Service stays `<pending>` on its external IP, check the events (`kubectl -n otel-demo describe svc frontend-proxy-public`). A DNS label that is already used in the region is a common cause: pick another `DNS_LABEL`, then reinstall.

If the demo works from a network outside the allowlist's VPN but not from the VPN itself, test with a plain `curl -sv --max-time 10 "http://${DEMO_DOMAIN_NAME}/"`. `Connection reset by peer` right after the connection opens means something on the VPN path is resetting the request, not the cluster (the Service, the NSG and the proxy are fine). Port 80 is the port this guide uses for that reason; non-standard ports such as 8080 and 8888 were reset on the Dynatrace VPN. To test a different network temporarily, add its public IP (`curl https://api.ipify.org`) to the allowlist as shown in step 8 and remove it afterwards.

## 7. Verify the public demo

Run these checks from a network that is in `ALLOWED_CIDRS` (for example connected to the VPN):

```sh
curl --fail --location "http://${DEMO_DOMAIN_NAME}/"
curl --fail --location "http://${DEMO_DOMAIN_NAME}/feature"
```

Open these URLs in a browser:

```text
http://<DEMO_DOMAIN_NAME>/
http://<DEMO_DOMAIN_NAME>/feature
http://<DEMO_DOMAIN_NAME>/jaeger/ui/
```

Then confirm the restriction works. From a network that is **not** in `ALLOWED_CIDRS` (VPN off, or a phone on cellular) the same `curl` must time out:

```sh
curl --max-time 10 "http://${DEMO_DOMAIN_NAME}/"
```

`verify-aks.sh` runs the infrastructure and application checks in one go:

```sh
./verify-aks.sh
```

## 8. Restrict or widen access later

The allowed source IPs are the `azure-allowed-ip-ranges` annotation on the `frontend-proxy-public` Service. To change them without reinstalling:

```sh
kubectl -n otel-demo annotate svc frontend-proxy-public --overwrite \
  service.beta.kubernetes.io/azure-allowed-ip-ranges="203.0.113.10/32,198.51.100.7/32"
```

Azure updates the network security group within about a minute. Also update `ALLOWED_CIDRS` in `.env`, or the next reinstall restores the old list.

## 9. Upgrade the demo

The demo chart does not support in-place upgrades. Remove it before installing a different chart version:

```sh
helm uninstall otel-demo --namespace otel-demo
kubectl delete namespace otel-demo
```

## 10. Tear down the Azure environment

Delete the demo first so Kubernetes removes the load balancer and public IP, then delete the resource group, which removes the cluster, node resource group, and everything else this guide created:

```sh
helm uninstall otel-demo --namespace otel-demo
kubectl delete namespace otel-demo --wait=true

az group delete --name "$RESOURCE_GROUP" --yes --no-wait
```

Confirm it is gone:

```sh
az group exists --name "$RESOURCE_GROUP"
```

Expect `false` once the deletion has finished. Remove the Dynatrace Kubernetes cluster entry in the Dynatrace UI if it should not remain.

## 11. Review primary Grail tags

This guide sets primary tags and fields in three places:

* namespace annotations: `primary_tags.app`, `dt.security_context`, `dt.cost.costcenter`, `dt.cost.product`
* per-workload `metadata.dynatrace.com/*` labels in the values file: `primary_tags.business_service`, `primary_tags.business_service_name`, `primary_tags.business_criticality`
* the collector `resource/dynatrace` processor: `primary_tags.monitoring_source` (on traces, metrics, and logs sent to Dynatrace)

Dynatrace adds each one as a top-level field on the telemetry. See [Primary Grail tags](https://docs.dynatrace.com/docs/manage/tags/primary-tags) and [Primary tags for OpenTelemetry](https://docs.dynatrace.com/docs/manage/tags/primary-tags/tags-domain-otel).

Review them with the DQL notebook in [primary-tags-notebook.json](../primary-tags-notebook.json). It checks the tags on spans, logs, service metrics, and Davis problems. To add it to your environment:

1. In the Dynatrace web UI, open the **Notebooks** app
2. Select **Upload** (next to **+ Notebook**)
3. Choose `primary-tags-notebook.json` from the parent `astroshop/` folder
4. When the notebook opens, run the sections to see the results
