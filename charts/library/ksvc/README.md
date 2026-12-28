# ksvc

Helm library chart for deploying **multiple Knative services** (or standard Deployments for long-running workloads such as websockets) with integrated CloudNativePG, Kafka event sources, DragonflyDB, optional Apache Gravitino/Iceberg REST lakehouse catalogs, and Flagger canary releases.

## Overview

This library chart provides a standardized way to deploy serverless applications on Kubernetes using Knative Serving. Consumers define one or more services via a `services:` map, and the library renders all required Kubernetes and Custom Resource manifests. A service can opt into a standard Kubernetes Deployment instead of Knative (see [Long-Running Services](#long-running-services-deployment-workload)).

Infrastructure resources (PostgreSQL, DragonflyDB, and the optional Gravitino lakehouse catalog) are shared globally across all services in the release, while Kafka event sources and Flagger canary configs are scoped per-source and per-service respectively.

> **Upgrading from 0.5.0?** See the repository [migration guide](../../../MIGRATION.md) for the multi-service move, the 0.7-0.10 additions, and the 1.0.0 API freeze.

## Architecture

```
Consumer Chart
  └── templates/common.yaml
        └── {{ include "ksvc.loader.generate" . }}
              ├── Validators (sink refs, required fields)
              ├── Per-service loop (services map)
              │     ├── Knative Service (default)
              │     │     ├── Object-bucket and Kafka env/envFrom bindings (opt-in)
              │     │     └── Flagger Canary (opt-in)
              │     └── Deployment workload (workload.type: Deployment, opt-in)
              │           ├── apps/v1 Deployment (object-bucket and Kafka bindings, opt-in)
              │           ├── core/v1 Service
              │           └── PodDisruptionBudget (opt-in)
              ├── Kafka Broker (kafka.broker.enabled, opt-in)
              │     ├── Broker ConfigMap
              │     └── Broker
              ├── Schema Registry connection ConfigMap (kafka.schemaRegistry.enabled, opt-in)
              ├── Kafka service binding ConfigMap + managed auth Secret (opt-in)
              ├── Per-source loop (kafka.sources map)
              │     ├── KafkaSource
              │     └── DLQ Knative Service (opt-in)
              ├── Per-trigger loop (kafka.triggers map)
              │     ├── Trigger
              │     └── Trigger DLQ Knative Service (opt-in)
              ├── Per-source loop (pingsources map)
              │     └── PingSource
              └── Global resources
                    ├── ObjectBucketClaim (per objectBuckets entry, opt-in)
                    ├── CephBucketTopic + CephBucketNotification (per enabled event, opt-in)
                    ├── KafkaTopic/Topic for bucket notifications and publish topics (managed Kafka, opt-in)
                    ├── CNPG Cluster, Pooler, Backup, ObjectStore, PodMonitor, Alerts
                    ├── Dragonfly
                    └── Gravitino Deployment, Service, ConfigMaps, optional PDB (lakehouse.gravitino.enabled, opt-in)
```

### Naming Conventions

| Resource | Name Pattern |
|----------|-------------|
| Knative Service | `<release>-<service-key>` (or `<release>-<nameOverride>` when set) |
| Flagger Canary | `<release>-<service-key>` (or `<release>-<nameOverride>` when set) |
| Deployment (Deployment mode) | `<release>-<service-key>` (or `<release>-<nameOverride>` when set) |
| core/v1 Service (Deployment mode) | `<release>-<service-key>` (shares the Deployment's name) |
| PodDisruptionBudget (Deployment mode, opt-in) | `<release>-<service-key>` |
| KafkaSource | `<release>-<source-key>-kafka-source` |
| DLQ Service | `<release>-<source-key>-dlq` |
| Broker ConfigMap | `<release>-kafka-broker-config` (when `kafka.broker.enabled: true`) |
| Broker | `<release>-kafka-broker` (when `kafka.broker.enabled: true`) |
| Schema registry ConfigMap | `<release>-schema-registry-connection` (when `kafka.schemaRegistry.enabled: true`) |
| Kafka connection ConfigMap (opt-in) | `<release>-kafka-connection` (or `<release>-<service-key>-kafka-connection` when bound services differ) |
| Kafka binding auth Secret (opt-in) | `<release>-kafka-binding-auth` (managed SCRAM username) |
| Trigger | `<release>-<trigger-key>-trigger` (per `kafka.triggers` entry) |
| Trigger DLQ Service | `<release>-<trigger-key>-trigger-dlq` (per trigger with `dlq.enabled: true`) |
| PingSource | `<release>-<source-key>-ping-source` (per `pingsources` entry) |
| CNPG Cluster | `<release>` (global) |
| Dragonfly | `<release>` (global) |
| Gravitino Deployment / Service / PDB (opt-in) | `<release>-gravitino` (global) |
| Gravitino server ConfigMap (opt-in) | `<release>-gravitino-config` |
| Gravitino connection ConfigMap (opt-in) | `<release>-gravitino-connection` |
| ObjectBucketClaim | `<release>-<key>` (per `objectBuckets` entry) |
| CephBucketTopic / Kafka topic | `<release>-<bucket-key>-<event-key>` (per enabled notification; `topicName` overrides) |
| CephBucketNotification | `<release>-<bucket-key>-<event-key>` (hashed to 43 chars when longer; Rook's OBC label limit) |

In Deployment mode the Deployment, the core/v1 Service, and any PodDisruptionBudget all share the `<release>-<service-key>` name. Sharing a name across kinds is legal in Kubernetes; the resources are linked by selectors, not by name.

Use `nameOverride: ""` on a service entry to produce just `<release>` with no suffix — useful for single-service deployments or kustomize compatibility.

ObjectBucketClaim names are sanitized the same way as the others: truncated to 63 chars, trailing `-` trimmed, and `_` replaced with `-`. The provisioner names the claim's Secret and ConfigMap after the claim, and the entry's default `bucketName` equals this claim name unless you set `objectBuckets.<key>.bucketName`.

## Quick Start

1.  Create a new Helm chart:
    ```bash
    helm create my-service
    rm -rf my-service/templates/*
    ```

2.  Add the dependency to `Chart.yaml`:
    ```yaml
    dependencies:
      - name: ksvc
        version: 2.8.0
        repository: oci://ghcr.io/enchantednatures/charts
    ```

3.  Create `my-service/templates/common.yaml`:
    ```yaml
    {{- include "ksvc.loader.generate" . }}
    ```

4.  Configure `values.yaml`:
    ```yaml
    services:
      api:
        image:
          repository: ghcr.io/my-org/my-api
          tag: v1.0.0
      worker:
        image:
          repository: ghcr.io/my-org/my-worker
          tag: v1.0.0
    ```

    This renders two Knative Services: `my-service-api` and `my-service-worker`.

## Resources Rendered

| Feature | Resources Rendered | Scope |
|---------|-------------------|-------|
| **Services** | Knative Service (per entry in `services`) | Per-service |
| **Long-running services (opt-in)** | apps/v1 Deployment + core/v1 Service + optional policy/v1 PodDisruptionBudget (per service with `workload.type: Deployment`) | Per-service |
| **Flagger** | Canary (per service with `flagger.enabled: true`) | Per-service |
| **Kafka** | KafkaSource (per entry in `kafka.sources`) | Per-source |
| **Kafka DLQ** | Knative Service (per source with `dlq.enabled: true`) | Per-source |
| **Kafka Broker (opt-in)** | ConfigMap + Broker (when `kafka.broker.enabled: true`) | Global |
| **Kafka Triggers (opt-in)** | Trigger + optional Knative Service DLQ (per entry in `kafka.triggers`) | Per-trigger |
| **Schema Registry (opt-in)** | Connection ConfigMap (when `kafka.schemaRegistry.enabled: true`; external registry references only) | Global |
| **Kafka connection binding (opt-in)** | Connection ConfigMap + env/envFrom entries, SCRAM username Secret, and optional TLS Secret mounts on the referenced Knative Service or Deployment | Per-service |
| **PingSource** | PingSource (per entry in `pingsources`) | Per-source |
| **PostgreSQL** | Cluster, Pooler, ObjectStore, ScheduledBackup, PodMonitor, PrometheusRule | Global |
| **DragonflyDB** | Dragonfly | Global |
| **Gravitino/Iceberg (opt-in)** | Deployment, Service, server ConfigMap, connection ConfigMap, optional PodDisruptionBudget | Global |
| **Object Buckets (opt-in)** | ObjectBucketClaim (per entry in `objectBuckets`) | Global |
| **App bucket access (opt-in)** | Env/envFrom entries on the referenced Knative Service or Deployment | Per-service |
| **Bucket notifications (opt-in)** | CephBucketTopic + CephBucketNotification + KafkaTopic/Topic (per enabled event) | Global |
| **Kafka publish topics (opt-in)** | KafkaTopic/Topic (per distinct entry in `kafka.topics`, when `kafka.cluster.topics.create: true`) | Global |
| **Kyverno (opt-in)** | NamespacedValidatingPolicy (3x: Knative scaling, CNPG instances, Dragonfly replicas/PDB) | Namespace |

## Feature maturity

Feature maturity follows the [versioning and deprecation policy](../../../CONTRIBUTING.md#versioning-and-deprecation). Stable features follow that policy. Experimental features may change in a minor release.

| Feature | Maturity | Notes |
|---------|----------|-------|
| Global settings (`global.*`) | Stable | Follows the versioning policy. |
| Services (Knative workload) | Stable | Follows the versioning policy. |
| Deployment workload (`workload.type: Deployment`) | Stable | Follows the versioning policy. |
| PostgreSQL (CloudNativePG) | Stable | Follows the versioning policy. |
| Dragonfly | Stable | Follows the versioning policy. |
| Lakehouse Gravitino (`lakehouse.gravitino`) | Experimental | First cut: external JDBC metastore/catalog only, no Iceberg REST auth wiring or service binding yet. |
| Flagger canary | Stable | Follows the versioning policy. |
| Object buckets (`objectBuckets`) | Stable | Follows the versioning policy. |
| App bucket access (`services.<key>.objectBuckets`) | Stable | Follows the versioning policy. |
| Bucket notifications (`objectBuckets.<key>.notifications`) | Experimental | Per-event queues on the managed Kafka cluster with independent partitions, prefix/suffix filters, sink services, and topic name templates. TLS and SCRAM authentication are supported. |
| PingSource | Stable | Follows the versioning policy. |
| KafkaSource and DLQ | Stable | Follows the versioning policy. |
| cert-manager integration | Stable | Follows the versioning policy. |
| Managed Kafka (Strimzi and Redpanda) | Experimental | May change in a minor release. |
| Kafka service binding (`services.<key>.kafka`) | Experimental | Managed Kafka is Experimental; external plaintext/TLS/SASL bindings are validated at render time. |
| Kafka Broker and Trigger | Experimental | May change in a minor release. |
| Schema registry (`kafka.schemaRegistry`) | Experimental | Phase 1 external/existing registry connection metadata only; managed registry deployment and service-level binding are follow-ups. |
| Kyverno guardrails | Experimental | May change in a minor release. |

## Values Reference

> **Schema validation note:** Helm does **not** validate a library chart's `values.schema.json` against consumer values passed through the loader — the schema above `ksvc`'s own install only. Render-time checks enforced by `_validators.tpl` (required fields, cross-references, cert-manager issuers) are the true enforcement; CI validates example values against this schema. If a "required" check matters, also rely on the validator behavior.
>
> Scaling and replica/instance counts are also enforced at render time by `_validators.tpl`: service scaling (`minScale`, `maxScale`, `target`, `containerConcurrency`, `timeoutSeconds`), postgres instances (1–16), pooler instances (≥ 1), Dragonfly replicas (1–16), and Gravitino replicas (1–16), ports, probes, PDB bounds, required JDBC URLs/Secret refs, and the `objectBuckets` warehouse reference. The Dragonfly PDB rules are checked too: `minAvailable` and `maxUnavailable` are mutually exclusive (setting both non-zero now fails rendering) and `minAvailable` must be `<= replicas`. The Gravitino PDB follows the same mutual-exclusion rule and requires exactly one bound when enabled. Kafka service bindings validate explicit bootstrap, security-protocol, TLS, and SASL overrides against the derived managed cluster (or external connection), require external TLS CA Secrets and SASL user/password Secrets, reject invalid ConfigMap/Secret/env names and duplicate env targets, and fail on dangling topic/source references or unknown fields.

The table below is generated from [`values.yaml`](values.yaml) by
[helm-docs](https://github.com/norwoodj/helm-docs) — do not edit it by hand,
run `make docs` instead.

`services`, `kafka.sources`, `kafka.topics`, `pingsources`, and
`objectBuckets` are keyed maps:
use any consumer-chosen key. The generated table uses the default example key
(`api`) for `services`. Because `kafka.sources`, `kafka.topics`, `pingsources`,
and `objectBuckets` ship empty, their per-entry schemas are documented in the
sections following the table.

## Values

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| dragonfly.affinity | object | `{}` | Pod affinity rules. |
| dragonfly.args | list | `[]` | Extra Dragonfly CLI arguments (e.g. `--cluster_mode=emulated`). |
| dragonfly.authentication.clientCaCertSecret.key | string | `"ca.crt"` | Key within the client CA Secret. |
| dragonfly.authentication.clientCaCertSecret.name | string | `""` | Secret containing the mTLS client CA certificate. |
| dragonfly.authentication.passwordFromSecret.key | string | `"password"` | Key within the password Secret. |
| dragonfly.authentication.passwordFromSecret.name | string | `""` | Secret containing the Dragonfly password. |
| dragonfly.containerSecurityContext | object | `{}` | Container-level security context. |
| dragonfly.enabled | bool | `false` | Enable the DragonflyDB cache cluster. |
| dragonfly.env | list | `[]` | Extra environment variables for the Dragonfly container. |
| dragonfly.image | string | `"docker.dragonflydb.io/dragonflydb/dragonfly"` | DragonflyDB container image repository. |
| dragonfly.imageTag | string | `"v1.21.2"` | DragonflyDB container image tag. |
| dragonfly.nodeSelector | object | `{}` | Node selector for the Dragonfly pods. |
| dragonfly.pdb.maxUnavailable | int | `0` | Maximum unavailable pods for the PodDisruptionBudget (mutually exclusive with `minAvailable`). |
| dragonfly.pdb.minAvailable | int | `2` | Minimum available pods for the PodDisruptionBudget (mutually exclusive with `maxUnavailable`). |
| dragonfly.podSecurityContext | object | `{}` | Pod-level security context. |
| dragonfly.priorityClassName | string | `""` | PriorityClass for the Dragonfly pods. |
| dragonfly.replicas | int | `3` | Total number of Dragonfly instances including the master (1–16). |
| dragonfly.resources | object | `500m`/`512Mi` requests, `1`/`1Gi` limits (see `values.yaml`) | Dragonfly container CPU/memory requests and limits. |
| dragonfly.serviceAccountName | string | `""` | ServiceAccount used by the Dragonfly pods. |
| dragonfly.serviceSpec.annotations | object | `{}` | Annotations for the Dragonfly Service. |
| dragonfly.serviceSpec.labels | object | `{}` | Labels for the Dragonfly Service. |
| dragonfly.serviceSpec.name | string | `""` | Override the generated Service name. |
| dragonfly.serviceSpec.nodePort | int | `0` | Node port (only used when `type` is `NodePort`). |
| dragonfly.serviceSpec.type | string | `"ClusterIP"` | Kubernetes Service type. |
| dragonfly.snapshot.bucketRef | string | `""` | Key of an `objectBuckets` entry used to derive the Dragonfly S3 snapshot dir, credentials, and endpoint. Empty disables derivation. |
| dragonfly.snapshot.cron | string | `"0 */6 * * *"` | Cron schedule for snapshots. |
| dragonfly.snapshot.dir | string | `""` | S3 backup path (`s3://bucket/path`); mutually exclusive with an existing PVC. Derived from `snapshot.bucketRef` when it is set. |
| dragonfly.snapshot.enableOnMasterOnly | bool | `true` | Take snapshots only on the master instance. |
| dragonfly.snapshot.enabled | bool | `false` | Enable snapshot persistence. |
| dragonfly.snapshot.existingPersistentVolumeClaimName | string | `""` | Use an existing PVC for snapshots (mutually exclusive with `dir` and `snapshot.bucketRef`). |
| dragonfly.snapshot.storage.size | string | `"10Gi"` | PVC size when neither `dir` nor an existing PVC is set. |
| dragonfly.snapshot.storage.storageClassName | string | `""` | StorageClass for the snapshot PVC. |
| dragonfly.tls.certManager.duration | string | `"2160h"` | Requested certificate lifetime. |
| dragonfly.tls.certManager.enabled | bool | `false` | Generate the Dragonfly TLS certificate via cert-manager. |
| dragonfly.tls.certManager.issuerRef.group | string | `""` | API group of the Dragonfly cert-manager issuer. |
| dragonfly.tls.certManager.issuerRef.kind | string | `""` | Kind of the Dragonfly cert-manager issuer. |
| dragonfly.tls.certManager.issuerRef.name | string | `""` | Override `global.certManager.issuerRef` for the Dragonfly certificate. |
| dragonfly.tls.certManager.renewBefore | string | `"360h"` | How long before expiry the certificate is renewed. |
| dragonfly.tls.secretName | string | `""` | Secret containing `tls.crt`/`tls.key`. Ignored when `tls.certManager.enabled` is true. |
| dragonfly.tolerations | list | `[]` | Pod tolerations. |
| dragonfly.topologySpreadConstraints | list | `[]` | Pod topology spread constraints. |
| flagger.loadTester.namespace | string | `"flagger-system"` | Namespace of the k6 load-tester service. Empty renders just `<serviceName>` (same namespace). |
| flagger.loadTester.path | string | `"/launch-test"` | Path of the k6 launch endpoint. |
| flagger.loadTester.port | int | `80` | Service port. Port 80 is omitted from the generated URL. |
| flagger.loadTester.scheme | string | `"http"` | URL scheme for the load-tester webhook. |
| flagger.loadTester.serviceName | string | `"k6-loadtester"` | Name of the k6 load-tester service. |
| global.annotations | object | `{}` | Annotations added to every rendered resource. |
| global.certManager.issuerRef.group | string | `"cert-manager.io"` | API group of the default cert-manager issuer. |
| global.certManager.issuerRef.kind | string | `"ClusterIssuer"` | Kind of the default cert-manager issuer (`Issuer` or `ClusterIssuer`). |
| global.certManager.issuerRef.name | string | `""` | Name of the default cert-manager Issuer/ClusterIssuer. |
| global.clusterDomain | string | `"cluster.local"` | Kubernetes cluster DNS domain used for generated service FQDNs (managed Kafka bootstrap addresses, Flagger k6 URLs, and certificate SANs). |
| global.fullnameOverride | string | `""` | Override the fully qualified release name used for resource names (defaults to `<release>-<chart>`). |
| global.labels | object | `{}` | Labels added to every rendered resource. |
| global.nameOverride | string | `""` | Override the `app.kubernetes.io/name` label for release-wide resources (defaults to the release fullname). Does not change resource names. |
| kafka.bootstrapServers[0] | string | `"kafka.kafka.svc.cluster.local:9092"` |  |
| kafka.broker.annotations | object | `{}` | Annotations added to the Broker. |
| kafka.broker.config.authSecretName | string | `""` | Secret containing the broker's Kafka auth credentials. |
| kafka.broker.config.extra | object | `{}` | Extra ConfigMap entries for the broker. |
| kafka.broker.config.topicPartitions | int | `10` | Default partition count for broker-created topics. |
| kafka.broker.config.topicReplicationFactor | int | `3` | Default replication factor for broker-created topics. |
| kafka.broker.delivery.backoffDelay | string | `"PT1S"` | Backoff delay (ISO 8601). |
| kafka.broker.delivery.backoffPolicy | string | `"exponential"` | Backoff policy (`linear` or `exponential`). |
| kafka.broker.delivery.deadLetterSink.enabled | bool | `false` | Enable a dead-letter sink for the broker. |
| kafka.broker.delivery.deadLetterSink.ref.apiVersion | string | `"serving.knative.dev/v1"` | API version of the dead-letter sink reference. |
| kafka.broker.delivery.deadLetterSink.ref.kind | string | `"Service"` | Kind of the dead-letter sink reference. |
| kafka.broker.delivery.deadLetterSink.ref.name | string | `""` | Name of the dead-letter sink reference. |
| kafka.broker.delivery.deadLetterSink.uri | string | `""` | URI for the dead-letter sink (mutually exclusive with `ref`). |
| kafka.broker.delivery.retry | int | `5` | Delivery retry count. |
| kafka.broker.enabled | bool | `false` | Enable a Knative Eventing Broker backed by Kafka. |
| kafka.broker.externalTopic | string | `""` | Pre-existing Kafka topic used for the broker's internal state. |
| kafka.cluster.auth.type | string | `"none"` | Managed authentication type (`none` or `scram`). With `scram`, the chart creates the managed KafkaUser/User and uses its SCRAM-SHA-512 credentials for KafkaSources and authenticated bucket notifications. |
| kafka.cluster.auth.username | string | `""` | Managed username. Defaults to `<fullname>-kafka-user`. |
| kafka.cluster.enabled | bool | `false` | Enable a chart-managed Kafka cluster. |
| kafka.cluster.listeners.plainPort | int | `9092` | Strimzi plaintext internal listener port. |
| kafka.cluster.listeners.tlsPort | int | `9093` | Strimzi TLS internal listener port; also the Redpanda Kafka API port. |
| kafka.cluster.name | string | `""` | Cluster name. Defaults to `<fullname>-kafka`; max 47 characters. |
| kafka.cluster.provider | string | `"strimzi"` | Managed Kafka provider (`strimzi` or `redpanda`). |
| kafka.cluster.redpanda.extraClusterSpec | object | `{}` | Extra fields merged into the Redpanda `spec.clusterSpec`. Do not set `config.cluster.auto_create_topics_enabled: true` while `topics.create` is true; the chart owns managed topic lifecycle. |
| kafka.cluster.redpanda.sasl.secretRef | string | `""` | Superuser Secret for managed Redpanda SCRAM. |
| kafka.cluster.replicas | int | `3` | Broker/controller replicas (1-16). |
| kafka.cluster.resources.limits.cpu | string | `"2"` | CPU limit per broker. |
| kafka.cluster.resources.limits.memory | string | `"4Gi"` | Memory limit per broker. |
| kafka.cluster.resources.requests.cpu | string | `"500m"` | CPU request per broker. |
| kafka.cluster.resources.requests.memory | string | `"1Gi"` | Memory request per broker. |
| kafka.cluster.storage.size | string | `"20Gi"` | Persistent volume size per broker. |
| kafka.cluster.storage.storageClassName | string | `""` | StorageClass for broker volumes. |
| kafka.cluster.strimzi.extraSpec | object | `{}` | Extra fields merged into the Kafka `spec`. Do not set `kafka.config["auto.create.topics.enable"]: true` while `topics.create` is true; the chart owns managed topic lifecycle. An explicit positive `kafka.config["min.insync.replicas"]` participates in publish-topic `replicationFactor` floor validation. |
| kafka.cluster.strimzi.metadataVersion | string | `""` | Kafka metadata version (empty uses the operator default). |
| kafka.cluster.strimzi.nodePoolExtraSpec | object | `{}` | Extra fields merged into the KafkaNodePool `spec`. |
| kafka.cluster.strimzi.version | string | `""` | Strimzi Kafka version (empty uses the operator default). |
| kafka.cluster.tls.certManager.caIssuerName | string | `""` | Override the generated CA Issuer name (`<fullname>-kafka-ca-issuer`). |
| kafka.cluster.tls.certManager.caSecretName | string | `""` | Override the generated CA Secret name (`<fullname>-kafka-ca`). |
| kafka.cluster.tls.certManager.clientAuth | bool | `false` | Also issue a client certificate for mTLS (KafkaSource and app). Requires kafka.cluster.tls.enabled=true and certManager.enabled=true; not supported with Strimzi SCRAM authentication. For Strimzi, the chart also wires clientsCa to the same cert-manager CA. |
| kafka.cluster.tls.certManager.enabled | bool | `false` | Generate the managed Kafka TLS chain with cert-manager (opt-in). |
| kafka.cluster.tls.certManager.issuerRef.group | string | `"cert-manager.io"` | API group of the cert-manager issuer. |
| kafka.cluster.tls.certManager.issuerRef.kind | string | `"ClusterIssuer"` | Kind of the cert-manager issuer (`Issuer` or `ClusterIssuer`). |
| kafka.cluster.tls.certManager.issuerRef.name | string | `""` | Name of the cert-manager Issuer/ClusterIssuer for the CA. |
| kafka.cluster.tls.enabled | bool | `false` | Enable the internal TLS listener. |
| kafka.cluster.topics.create | bool | `true` | Create managed topic resources (source, enabled bucket-notification, and `kafka.topics` publish topics) on the cluster. The chart owns the managed topic lifecycle: enabling provider auto-create (Redpanda `auto_create_topics_enabled` or Strimzi `auto.create.topics.enable`) while this is true fails rendering. Each topic adds a Topic/KafkaTopic readiness gate to the Helm release. Set to false to render no topic CRs; the topics must already exist, while publish-topic ACLs still apply. When false, bucket-notification topics and ACLs must already exist (or provider auto-create must be allowed). |
| kafka.cluster.topics.partitions | int | `3` | Default partition count for created topics; used when kafka.sources.<key>.partitions or a notification's partitions are not set. |
| kafka.schemaRegistry.auth.enabled | bool | `false` | Emit auth Secret reference metadata in the connection ConfigMap. |
| kafka.schemaRegistry.auth.existingSecret.name | string | `""` | Existing Secret name containing the bearer token (DNS-1123 subdomain, each label 1-63 characters, max 253 total); required when `auth.enabled` is true. |
| kafka.schemaRegistry.auth.tokenKey | string | `"token"` | Key in `auth.existingSecret.name` containing the bearer token. |
| kafka.schemaRegistry.compatibility | string | `"BACKWARD"` | Schema compatibility mode (Confluent-compatible): `BACKWARD`, `BACKWARD_TRANSITIVE`, `FORWARD`, `FORWARD_TRANSITIVE`, `FULL`, `FULL_TRANSITIVE`, or `NONE`. |
| kafka.schemaRegistry.enabled | bool | `false` | Enable the schema registry connection ConfigMap. |
| kafka.schemaRegistry.endpoint | string | `""` | Schema registry base URL (`http://` or `https://` with a host and optional port 1-65535); required when enabled. |
| kafka.schemaRegistry.tls.caCertKey | string | `"ca.crt"` | Key in `tls.caCertSecret` containing the CA certificate bundle; validated only when `tls.caCertSecret` is set. |
| kafka.schemaRegistry.tls.caCertSecret | string | `""` | Existing Secret name containing the CA certificate bundle (DNS-1123 subdomain, each label 1-63 characters, max 253 total). |
| kafka.schemaRegistry.tls.certKey | string | `"tls.crt"` | Key in `tls.certSecret` containing the client certificate; validated only when `tls.certSecret` is set. |
| kafka.schemaRegistry.tls.certSecret | string | `""` | Existing Secret name containing the client certificate (mTLS); must be paired with `tls.keySecret`. |
| kafka.schemaRegistry.tls.enabled | bool | `false` | Emit TLS Secret reference metadata in the connection ConfigMap. |
| kafka.schemaRegistry.tls.keyKey | string | `"tls.key"` | Key in `tls.keySecret` containing the client private key; validated only when `tls.keySecret` is set. |
| kafka.schemaRegistry.tls.keySecret | string | `""` | Existing Secret name containing the client private key (mTLS); must be paired with `tls.certSecret`. |
| kafka.sources | object | `{}` | Map of KafkaSource entries, keyed by source name. Each key renders a KafkaSource named `<release>-<key>-kafka-source`; every entry's `sink` must reference a key in `services` (validated at render time). Per-entry `annotations` must be a map of string keys to string values, merged over `global.annotations` (per-source keys win). Per-entry fields include `topic`, `partitions` (default kafka.cluster.topics.partitions), `consumers`, `consumerGroup`, `initialOffset`, `delivery`, `dlq`, and `net`. See the Kafka Event Sources section for the full schema. |
| kafka.topics | object | `{}` | Map of Kafka publish topic entries, keyed by a DNS-1123 label. Each entry's `topic` defaults to the map key when omitted or explicitly empty, and renders a topic resource when `kafka.cluster.topics.create` is true while granting the managed SCRAM user `Write`/`Describe` ACLs. Requires `kafka.cluster.enabled: true`; with `kafka.cluster.topics.create: false`, the topics must pre-exist. See the Kafka section of the chart README for the per-entry schema. |
| kafka.triggers | object | `{}` | Map of Kafka Trigger entries, keyed by trigger name. Each key renders a Trigger named `<release>-<key>-trigger`; every entry's `subscriber` must reference a key in `services` (validated at render time). Requires `kafka.broker.enabled: true`. See the Kafka Event Sources section for the per-entry schema. |
| kyverno.enabled | bool | `false` | Render the Kyverno admission policies. |
| kyverno.scaling.apiVersion | string | `"policies.kyverno.io/v1beta1"` | Policy `apiVersion` (`policies.kyverno.io/v1beta1` for Kyverno >= 1.16, `policies.kyverno.io/v1` for Kyverno >= 1.17). |
| kyverno.scaling.enabled | bool | `false` | Render the scaling/HA guardrail policies (Knative Service, CNPG instances, Dragonfly replicas/PDB). |
| kyverno.scaling.validationActions | list | `["Deny"]` | Enforcement actions (`Deny` and/or `Audit`). |
| lakehouse.gravitino.enabled | bool | `false` | Enable the Apache Gravitino server and Iceberg REST catalog. |
| lakehouse.gravitino.iceberg.auth.enabled | bool | `false` | Enable optional Iceberg REST client auth (currently unsupported; fails render validation with a clear message). |
| lakehouse.gravitino.iceberg.auth.existingSecret.key | string | `""` | Key within the auth Secret (unsupported in this first cut). |
| lakehouse.gravitino.iceberg.auth.existingSecret.name | string | `""` | Secret containing the Iceberg REST auth credential (unsupported in this first cut; fails render validation when set). |
| lakehouse.gravitino.iceberg.catalogName | string | `"lakehouse"` | Iceberg catalog name advertised in the connection ConfigMap and passed to the JDBC catalog backend. |
| lakehouse.gravitino.iceberg.jdbc.passwordSecretRef.key | string | `""` | Key within the password Secret. |
| lakehouse.gravitino.iceberg.jdbc.passwordSecretRef.name | string | `""` | Secret containing the Iceberg JDBC password. |
| lakehouse.gravitino.iceberg.jdbc.url | string | `""` | JDBC URL for the Iceberg catalog backend (`jdbc:postgresql://...` or `jdbc:mysql://...`). |
| lakehouse.gravitino.iceberg.jdbc.userSecretRef.key | string | `""` | Key within the username Secret. |
| lakehouse.gravitino.iceberg.jdbc.userSecretRef.name | string | `""` | Secret containing the Iceberg JDBC username. |
| lakehouse.gravitino.iceberg.port | int | `9001` | Port for the embedded Gravitino Iceberg REST auxiliary service. The REST endpoint is served at `/iceberg` on this port. |
| lakehouse.gravitino.iceberg.warehouse.bucketRef | string | `""` | Key of an `objectBuckets` entry used to derive the warehouse bucket name, endpoint URL, region, and claim-named S3 credentials. Required when Gravitino is enabled. |
| lakehouse.gravitino.iceberg.warehouse.endpointURL | string | `""` | Optional S3 endpoint URL override for the referenced bucket entry. |
| lakehouse.gravitino.iceberg.warehouse.path | string | `""` | Optional path joined under the derived `s3://<bucketName>/` warehouse URI. |
| lakehouse.gravitino.iceberg.warehouse.pathStyleAccess | bool | `true` | Enable S3 path-style access (default `true` for RGW-compatible S3). |
| lakehouse.gravitino.iceberg.warehouse.region | string | `""` | Optional region override for the referenced bucket entry. |
| lakehouse.gravitino.image.pullPolicy | string | `"IfNotPresent"` | Image pull policy (`Always`, `IfNotPresent`, or `Never`). |
| lakehouse.gravitino.image.repository | string | `"apache/gravitino"` | Gravitino container image repository. |
| lakehouse.gravitino.image.tag | string | `"2.0.0"` | Gravitino container image tag (pinned release; `latest` is rejected). |
| lakehouse.gravitino.metastore.jdbcUrl | string | `""` | External JDBC URL for Gravitino's relational metastore (`jdbc:postgresql://...` or `jdbc:mysql://...`). |
| lakehouse.gravitino.metastore.passwordSecretRef.key | string | `""` | Key within the password Secret. |
| lakehouse.gravitino.metastore.passwordSecretRef.name | string | `""` | Secret containing the metastore JDBC password. |
| lakehouse.gravitino.metastore.userSecretRef.key | string | `""` | Key within the username Secret. |
| lakehouse.gravitino.metastore.userSecretRef.name | string | `""` | Secret containing the metastore JDBC username. |
| lakehouse.gravitino.podDisruptionBudget.enabled | bool | `false` | Render a PodDisruptionBudget for Gravitino. |
| lakehouse.gravitino.podDisruptionBudget.maxUnavailable | int | `0` | Maximum unavailable pods (integer or percent string; mutually exclusive with `minAvailable`). |
| lakehouse.gravitino.podDisruptionBudget.minAvailable | int | `0` | Minimum available pods (integer or percent string; mutually exclusive with `maxUnavailable`). |
| lakehouse.gravitino.podSecurityContext | object | `{ fsGroup: 1000 }` | Pod-level security context. The default `fsGroup` lets the non-root Gravitino user write its emptyDir config/log/data volumes. |
| lakehouse.gravitino.port | int | `8090` | Gravitino main web server / health probe port (1–65535). |
| lakehouse.gravitino.probes.liveness | object | `GET /api/health/live` on `port` (see `values.yaml`) | Liveness probe for the Gravitino main server. |
| lakehouse.gravitino.probes.readiness | object | `GET /api/health/ready` on `port` (see `values.yaml`) | Readiness probe for the Gravitino main server. |
| lakehouse.gravitino.replicas | int | `1` | Number of Gravitino replicas (1–16). |
| lakehouse.gravitino.resources | object | `{}` (no requests or limits) | Gravitino CPU/memory requests and limits. |
| lakehouse.gravitino.securityContext | object | see `values.yaml` | Container security context (non-root, read-only root filesystem, dropped capabilities). |
| lakehouse.gravitino.service.annotations | object | `{}` | Annotations for the Gravitino Service, merged over `global.annotations`. |
| lakehouse.gravitino.service.labels | object | `{}` | Extra labels for the Gravitino Service. |
| lakehouse.gravitino.service.port | int | `8090` | Kubernetes Service port for the Gravitino main server. |
| lakehouse.gravitino.service.type | string | `"ClusterIP"` | Kubernetes Service type (`ClusterIP`, `NodePort`, or `LoadBalancer`). |
| objectBuckets | object | `{}` | Map of ObjectBucketClaim entries, keyed by an arbitrary bucket name. Each key renders an ObjectBucketClaim named `<release>-<key>`; see the Object Buckets section for the per-entry schema. |
| pingsources | object | `{}` | Map of PingSource entries, keyed by source name. Each key renders a PingSource named `<release>-<key>-ping-source`. When `kafka.broker.enabled` is true, every PingSource sinks to the Kafka Broker and must omit `sink`; otherwise `sink` must reference a key in `services` (validated at render time). Per-entry fields: `schedule`, `timezone`, `data`, `contentType`, `ceOverrides.extensions` (custom extensions only, never `type`), and `sink`. |
| postgres.backup.enabled | bool | `true` | Enable WAL archiving and scheduled backups. |
| postgres.backup.objectStore.bucketRef | string | `""` | Key of an `objectBuckets` entry used to derive the CNPG ObjectStore destinationPath, endpointURL, and credentials. Empty disables derivation. |
| postgres.backup.objectStore.data.compression | string | `"gzip"` | Compression algorithm for data backups (`snappy`, `gzip`, `bzip2` or `lz4`). |
| postgres.backup.objectStore.data.jobs | int | `2` | Number of parallel jobs for data backups. |
| postgres.backup.objectStore.destinationPath | string | `""` | Destination path for backups (e.g. `s3://bucket/path`). Derived from `bucketRef` when it is set. |
| postgres.backup.objectStore.endpointURL | string | `""` | S3 endpoint URL. Derived from the referenced bucket when `bucketRef` is set. |
| postgres.backup.objectStore.s3Credentials.accessKeyIdKey | string | `"ACCESS_KEY_ID"` | Key within the credentials Secret holding the access key id. |
| postgres.backup.objectStore.s3Credentials.secretAccessKeyKey | string | `"ACCESS_SECRET_KEY"` | Key within the credentials Secret holding the secret access key. |
| postgres.backup.objectStore.s3Credentials.secretName | string | `"postgres-backup-storage"` | Secret holding the S3 credentials. |
| postgres.backup.objectStore.wal.compression | string | `"gzip"` | Compression algorithm for WAL backups. |
| postgres.backup.objectStore.wal.maxParallel | int | `4` | Maximum number of parallel WAL uploads. |
| postgres.backup.retentionPolicy | string | `"30d"` | Backup retention period (e.g. `30d`). |
| postgres.backup.schedule | string | `"0 2 * * *"` | Cron schedule for backups. |
| postgres.backup.target | string | `"prefer-standby"` | Backup target (`prefer-standby` or `primary`). |
| postgres.certManager.enabled | bool | `false` | Generate PostgreSQL TLS certificates via cert-manager. |
| postgres.certManager.issuerRef.group | string | `""` | API group of the PostgreSQL cert-manager issuer. |
| postgres.certManager.issuerRef.kind | string | `""` | Kind of the PostgreSQL cert-manager issuer. |
| postgres.certManager.issuerRef.name | string | `""` | Override `global.certManager.issuerRef` for PostgreSQL certificates. |
| postgres.enabled | bool | `false` | Enable the CloudNativePG PostgreSQL cluster. |
| postgres.imageCatalog.name | string | `"postgresql"` | Name of the ClusterImageCatalog to pull the PostgreSQL image from. |
| postgres.instances | int | `3` | Number of PostgreSQL instances (1–16). |
| postgres.monitoring.alerts | object | see `values.yaml` | Alert thresholds for the Prometheus rules. |
| postgres.monitoring.enabled | bool | `true` | Enable the PodMonitor and Prometheus alert rules. |
| postgres.monitoring.podMonitor.interval | string | `"30s"` | Scrape interval. |
| postgres.monitoring.podMonitor.labels | object | `{"release":"prometheus"}` | Extra labels for the PodMonitor, merged over the chart labels. Set this to match the Prometheus Operator's podMonitorSelector. |
| postgres.monitoring.podMonitor.path | string | `"/metrics"` | Metrics path exposed by the CNPG instance manager. |
| postgres.monitoring.podMonitor.scheme | string | `"http"` | Metrics endpoint scheme (`http` or `https`). |
| postgres.monitoring.podMonitor.scrapeTimeout | string | `"10s"` | Scrape timeout. |
| postgres.monitoring.prometheusRule.interval | string | `"30s"` | Evaluation interval for the PostgreSQL rule group. |
| postgres.monitoring.prometheusRule.labels | object | `{"prometheus":"kube-prometheus"}` | Extra labels for the PrometheusRule, merged over the chart labels. Set this to match the Prometheus Operator's ruleSelector. |
| postgres.parameters | object | see `values.yaml` | PostgreSQL server configuration parameters (TLS 1.3, buffers, synchronous replication, ...). |
| postgres.pooler.enabled | bool | `true` | Enable the PgBouncer pooler. |
| postgres.pooler.instances | int | `3` | Number of pooler replicas (>= 1). |
| postgres.pooler.parameters | object | see `values.yaml` | PgBouncer configuration parameters. |
| postgres.pooler.poolMode | string | `"transaction"` | Pooler mode (`session` or `transaction`). |
| postgres.pooler.resources | object | see `values.yaml` | Pooler CPU/memory requests and limits. |
| postgres.pooler.type | string | `"rw"` | Pooler type (`rw` or `ro`). |
| postgres.postInitSQL | list | `["CREATE EXTENSION IF NOT EXISTS pg_stat_statements;"]` | SQL statements run after cluster initialization. The default enables only `pg_stat_statements`. Statement logging is intentionally off because `log_statement = 'all'` writes every statement — including credentials and PII — to the Postgres logs, and `log_min_duration_statement` duplicates slow-query logging. It is opt-in: append the `ALTER SYSTEM` statements shown in the comment below to enable it. |
| postgres.resources | object | `1`/`2Gi` requests, `2`/`4Gi` limits (see `values.yaml`) | Cluster CPU/memory requests and limits. |
| postgres.sharedPreloadLibraries | list | `["pg_stat_statements"]` | Shared libraries preloaded by PostgreSQL. |
| postgres.storage.size | string | `"200Gi"` | Persistent volume size per instance. |
| postgres.storage.storageClassName | string | `"standard"` | StorageClass for the instance volumes. |
| postgres.version | string | `"16"` | PostgreSQL major version. |
| services.api.annotations | object | see `values.yaml` | Annotations added to the Knative Service (Prometheus scraping enabled by default). `prometheus.io/port` follows `port` unless overridden here. |
| services.api.env | list | `[]` | Environment variables for the container. |
| services.api.envFrom | list | `[]` | envFrom sources (Secrets/ConfigMaps) for the container. |
| services.api.flagger.analysis.interval | string | `"1m"` | Interval between canary analysis checks (Go duration, e.g. `1m`). |
| services.api.flagger.analysis.maxWeight | int | `50` | Maximum traffic weight (%) assigned to the canary. |
| services.api.flagger.analysis.progressDeadlineSeconds | int | `120` | Maximum seconds for the canary to make progress before rollback. |
| services.api.flagger.analysis.stepWeight | int | `10` | Traffic weight increment (%) per successful step. |
| services.api.flagger.analysis.threshold | int | `5` | Number of failed checks before the canary is rolled back. |
| services.api.flagger.enabled | bool | `false` | Enable a Flagger canary for this service. |
| services.api.flagger.loadTest.duration | string | `"1m"` | Duration of the k6 load test. |
| services.api.flagger.loadTest.enabled | bool | `true` | Enable k6 load testing during canary analysis. |
| services.api.flagger.loadTest.errorRateThreshold | float | `0.01` | Maximum error rate (fraction) tolerated by the load test. |
| services.api.flagger.loadTest.p95ThresholdMs | int | `500` | p95 latency threshold (ms) for the load test. |
| services.api.flagger.loadTest.path | string | `"/"` | Path used by the rollout load test (k6 script default). |
| services.api.flagger.loadTest.script | string | `""` | Override the entire k6 load-test script. |
| services.api.flagger.loadTest.smokePath | string | `"/health/live"` | Path used by the pre-rollout smoke test (k6 script default). |
| services.api.flagger.loadTest.smokeTimeout | string | `"1m"` | Timeout for the smoke-test webhook (Go duration). |
| services.api.flagger.loadTest.timeout | string | `"5m"` | Timeout for the load-test webhook (Go duration). |
| services.api.flagger.loadTest.vus | int | `10` | Number of virtual users for the k6 load test. |
| services.api.flagger.loadTest.webhookUrl | string | `""` | Full URL of the k6 webhook service that starts load tests. Empty derives from `flagger.loadTester`. |
| services.api.flagger.metrics.latencyP99ThresholdMs | int | `500` | Maximum p99 latency (ms) allowed during analysis. |
| services.api.flagger.metrics.successRateThreshold | int | `99` | Minimum success rate (%) required to promote the canary. |
| services.api.image.fluxImagePolicy | string | `""` | Flux image policy annotation. |
| services.api.image.imagePullSecrets | list | `[]` | List of imagePullSecrets attached to the pod spec (private registries). |
| services.api.image.pullPolicy | string | `"IfNotPresent"` | Image pull policy. |
| services.api.image.repository | string | `""` | Container image repository. |
| services.api.image.tag | string | `"latest"` | Container image tag. |
| services.api.kafka | object | `{}` | Kafka connection binding for this service. Opt-in. Derives connection metadata from `kafka.cluster` when a managed cluster is enabled, otherwise from `kafka.bootstrapServers`, with optional explicit overrides validated against those sources. The chart renders a `<release>-kafka-connection` ConfigMap with non-secret metadata (`KAFKA_BOOTSTRAP_SERVERS`, `KAFKA_SECURITY_PROTOCOL`, and, when applicable, `KAFKA_SASL_MECHANISM`, `KAFKA_SSL_CA_CERT`, `KAFKA_SSL_CERT`, and `KAFKA_SSL_KEY` file locations) when a service binds. Credentials are injected via `secretKeyRef`, and TLS certificates are mounted from Secrets at `/etc/ssl/kafka`. Supported keys:   mode: env (default) injects individual variables named by `envNames`;         envFrom adds the ConfigMap and SCRAM credential Secrets to         `envFrom`.   configMapName: reference an existing external ConfigMap instead of the         chart-managed one (cannot be combined with metadata overrides).   envNames: target variables for `bootstrapServers`, `securityProtocol`,         `saslMechanism`, `saslUsername`, `saslPassword`, `sslCaCert`,         `sslCert`, and `sslKey`; set a target to "" to skip it. Also         accepts `topics` and `sources` maps of topic/source key to target         variable name; source keys must exist in `kafka.sources` and sink         to this service. Topic/source variables are rendered as literal         resolved topic names. Defaults: KAFKA_BOOTSTRAP_SERVERS,         KAFKA_SECURITY_PROTOCOL, KAFKA_SASL_MECHANISM,         KAFKA_SASL_USERNAME, KAFKA_SASL_PASSWORD, KAFKA_SSL_CA_CERT,         KAFKA_SSL_CERT, KAFKA_SSL_KEY.   bootstrapServers: optional explicit list (or comma-separated string)         overriding `kafka.bootstrapServers`; must match the derived value         when `kafka.cluster.enabled=true`.   securityProtocol: optional explicit PLAINTEXT, SSL, SASL_PLAINTEXT, or         SASL_SSL; validated against effective TLS/SASL settings.   tls: `enabled` (defaults to `kafka.cluster.tls.enabled` when managed),         `caCertSecret`/`caCertKey` (default `ca.crt`),         `certSecret`/`certKey` (default `tls.crt`), and         `keySecret`/`keyKey` (default `tls.key`). External TLS requires a         CA Secret; client cert/key are optional as a pair. Managed         clusters derive the CA/client Secrets and reject contradictions.   sasl: `enabled` (defaults to `kafka.cluster.auth.type == scram` when         managed), `mechanism` (PLAIN, SCRAM-SHA-256, or SCRAM-SHA-512;         default SCRAM-SHA-512), `userSecret`/`userKey` (default `user`),         and `passwordSecret`/`passwordKey` (default `password`). External         SASL requires both Secrets; managed clusters derive the SCRAM         username and password Secrets. Generated variables are placed before existing `env` entries so dependent `$(VAR)` references expand; existing `env` entries with the same target name win. Example:   kafka:     configMapName: ""     envNames:       bootstrapServers: KAFKA_BOOTSTRAP_SERVERS       securityProtocol: KAFKA_SECURITY_PROTOCOL       topics:         outgoing-events: KAFKA_TOPIC_OUTGOING       sources:         incoming-events: KAFKA_TOPIC_INCOMING |
| services.api.labels | object | `{}` | Additional labels for the Knative Service. |
| services.api.objectBuckets | object | `{}` | Object buckets to expose to this service. Keys must exist in the top-level `objectBuckets` map. Each binding supports:   mode: envFrom (default) injects the claim Secret and ConfigMap;         env injects individual variables with names from `envNames`.   configMapName / secretName: override the provisioner-generated names         (default `<release>-<bucket-key>`).   envNames: target variable names when mode is env. The source keys are         BUCKET_NAME, BUCKET_HOST, BUCKET_PORT, AWS_ACCESS_KEY_ID, and         AWS_SECRET_ACCESS_KEY; set a target to "" to skip it. Example:   objectBuckets:     uploads:       mode: env       envNames:         bucketName: S3_BUCKET         bucketHost: S3_HOST         bucketPort: S3_PORT         accessKeyId: S3_ACCESS_KEY_ID         secretAccessKey: S3_SECRET_ACCESS_KEY |
| services.api.podAnnotations | object | see `values.yaml` | Annotations added to the pod template (Prometheus scraping enabled by default). `prometheus.io/port` follows `port` unless overridden here. |
| services.api.podDisruptionBudget.enabled | bool | `false` | Render a PodDisruptionBudget for this service. |
| services.api.podDisruptionBudget.maxUnavailable | int | `0` | Maximum unavailable pods (integer or percent string). |
| services.api.podDisruptionBudget.minAvailable | int | `0` | Minimum available pods (integer or percent string). |
| services.api.port | int | `8080` | Container port for the service. In Deployment mode it is also the Deployment container port and the core Service `targetPort`. |
| services.api.probes.liveness | object | see `values.yaml` | Liveness probe configuration (`httpGet`). |
| services.api.probes.readiness | object | see `values.yaml` | Readiness probe configuration (`httpGet`). |
| services.api.resources | object | `100m`/`64Mi` requests, `500m`/`256Mi` limits (see `values.yaml`) | Container CPU/memory requests and limits. |
| services.api.scaling.class | string | `""` | Autoscaler class (e.g. `kpa.autoscaling.knative.dev` or `hpa.autoscaling.knative.dev`). |
| services.api.scaling.containerConcurrency | int | `100` | Maximum concurrent requests per pod. |
| services.api.scaling.maxScale | int | `10` | Maximum number of replicas. |
| services.api.scaling.metric | string | `""` | Autoscaling metric: `concurrency`, `rps` (KPA), or `cpu`, `memory`, custom metric (HPA class only). Empty falls back to the Knative default (`concurrency`). |
| services.api.scaling.minScale | int | `1` | Minimum number of replicas. |
| services.api.scaling.target | int | `100` | Autoscaling target (requests in flight per pod for the KPA). |
| services.api.scaling.timeoutSeconds | int | `300` | Request timeout in seconds. |
| services.api.securityContext | object | see `values.yaml` | Container security context (non-root, read-only root fs, drops all capabilities). |
| services.api.service.annotations | object | `{}` | Annotations for the core Service, merged over `global.annotations`. |
| services.api.service.externalTrafficPolicy | string | `""` | External traffic policy: empty, `Cluster`, or `Local`. Only meaningful for `NodePort`/`LoadBalancer`; an empty value renders no field, and a non-empty value is rejected when `service.type` is `ClusterIP`. |
| services.api.service.labels | object | `{}` | Extra labels for the core Service. |
| services.api.service.port | int | `80` | Service port. The container `targetPort` always follows the service entry's `port` value above. |
| services.api.service.sessionAffinity | string | `"None"` | Session affinity: `None` or `ClientIP`. |
| services.api.service.sessionAffinityConfig.clientIP.timeoutSeconds | int | `10800` | ClientIP affinity timeout in seconds (rendered only when `sessionAffinity` is `ClientIP`). |
| services.api.service.type | string | `"ClusterIP"` | Service type: `ClusterIP`, `NodePort`, or `LoadBalancer`. |
| services.api.serviceAccountName | string | `""` | Name of an existing Kubernetes ServiceAccount used by the workload pods (Knative Service or Deployment). Empty uses the namespace default ServiceAccount. The chart only references an existing ServiceAccount; it does not create ServiceAccounts or RBAC. |
| services.api.volumeMounts | list | `[]` | Additional volume mounts for the container. |
| services.api.volumes | list | `[]` | Additional pod volumes. |
| services.api.workload.preStopSleepSeconds | int | `0` | Extra sleep before SIGTERM, via a preStop hook, so endpoint removal can propagate (Deployment mode only). Requires `/bin/sh` and `sleep` in the image; must be lower than `terminationGracePeriodSeconds`. |
| services.api.workload.replicas | int | `1` | Replica count (Deployment mode only). |
| services.api.workload.strategy.maxSurge | int | `1` | Maximum surge pods during a rolling update (integer or percent string). Applies only to `type: RollingUpdate`; when `type: Recreate`, leave this at its default (`1`). |
| services.api.workload.strategy.maxUnavailable | int | `0` | Maximum unavailable pods during a rolling update (integer or percent string). Applies only to `type: RollingUpdate`; when `type: Recreate`, leave this at its default (`0`). |
| services.api.workload.strategy.type | string | `"RollingUpdate"` | Deployment strategy type: `RollingUpdate` or `Recreate` (Deployment mode only; `Recreate` requires `workload.type: Deployment` and fails rendering on Knative workloads). Use `Recreate` for single-replica workloads that cannot run two pods at once (for example ReadWriteOnce volumes). `Recreate` terminates all old pods before starting new ones, so it causes downtime. |
| services.api.workload.terminationGracePeriodSeconds | int | `300` | Seconds the kubelet allows the pod to terminate (Deployment mode only). |
| services.api.workload.type | string | `"Knative"` | Workload kind: `Knative` or `Deployment`. |

## Global Settings

`global.clusterDomain` (default `cluster.local`) is the DNS domain used for generated service FQDNs. Set it on clusters that use a custom Kubernetes cluster domain; it affects managed Kafka bootstrap addresses, Flagger k6 service URLs, and the DNS SANs on chart-generated certificates.

```yaml
global:
  clusterDomain: example.internal
```

`global.labels`, `global.annotations`, `global.nameOverride`, `global.fullnameOverride`, and `global.certManager.issuerRef` are documented in the generated values table above.

## Flagger Canaries

Set `services.<key>.flagger.enabled: true` to render a Flagger `Canary` for a Knative service. The canary requires a Flagger installation configured with the Knative provider and a metrics provider.

The load-test webhook URL defaults to `flagger.loadTester`, so the k6 namespace is no longer baked into each service:

```yaml
flagger:
  loadTester:
    namespace: flagger-system
    serviceName: k6-loadtester
    scheme: http
    port: 80
    path: /launch-test

services:
  api:
    flagger:
      enabled: true
      loadTest:
        enabled: true
        # Empty derives from flagger.loadTester; set it to override per service.
        webhookUrl: ""
        smokePath: /health/live
        path: /
        smokeTimeout: 1m
        timeout: 5m
```

The generated k6 scripts call the canary service through `<service>-canary.<namespace>.svc.<global.clusterDomain>`. Override `loadTest.script` to replace the entire script.

## Long-Running Services (Deployment Workload)

Knative is the default workload, and it fits request/response services well. For connections that outlive a request, such as websocket servers or streaming gateways, Knative's request timeout (`services.<key>.scaling.timeoutSeconds`, default `300`) and scale-to-zero behavior are the wrong tool. Set `services.<key>.workload.type: Deployment` to render a standard `apps/v1` Deployment behind a core `v1` Service instead:

```yaml
services:
  gateway:
    image:
      repository: ghcr.io/my-org/websocket-gateway
      tag: v1.0.0
    workload:
      type: Deployment
      replicas: 2
    service:
      type: LoadBalancer
      port: 80
```

Every service entry with `workload.type: Deployment` renders a Deployment and a core Service, plus a `policy/v1` PodDisruptionBudget when `services.<key>.podDisruptionBudget.enabled` is `true`. Deployments roll out with `workload.strategy.type: RollingUpdate` by default; set `Recreate` for workloads that must not run old and new pods at the same time. All keys are listed in the generated values table above. Knative remains the default; existing entries render exactly as before.

### Service account

Set `services.<key>.serviceAccountName` to run the pods under an existing Kubernetes ServiceAccount. The same value works for Knative Services and Deployment workloads and renders `spec.template.spec.serviceAccountName` only when non-empty. Leaving it empty uses the namespace's default ServiceAccount and keeps the rendered output unchanged.

```yaml
services:
  gateway:
    image:
      repository: ghcr.io/my-org/websocket-gateway
      tag: v1.0.0
    serviceAccountName: websocket-gateway
    workload:
      type: Deployment
```

The chart only references an existing ServiceAccount; it does not create ServiceAccounts or RBAC (Roles, RoleBindings, ClusterRoles, or service-account tokens). Create the ServiceAccount and any permissions separately, for example in GitOps alongside the release. A non-empty value must be a valid Kubernetes ServiceAccount name (a DNS-1123 subdomain of at most 253 characters, using lowercase letters, digits, hyphens, and dots, with each dot-separated component starting and ending with a letter or digit and no empty components); invalid names fail rendering.

### Metadata mapping

*   `services.<key>.annotations` and `services.<key>.labels` apply to the Deployment's metadata (mirroring the Knative Service mapping). Since the Deployment and the core Service both carry the shared service label set, `services.<key>.labels` also lands on the Service.
*   `services.<key>.podAnnotations` apply to the Pod template.
*   `services.<key>.service.annotations` and `services.<key>.service.labels` apply to the core Service only (not the Deployment or its pods). Cloud load-balancer idle-timeout annotations belong here.

### Graceful shutdown

On pod termination the order is: endpoint removal from the Service, then the `preStop` hook (if any), then `SIGTERM`, then `SIGKILL` when `terminationGracePeriodSeconds` runs out. Your app must handle `SIGTERM` to drain; otherwise the connection is cut.

Keep `terminationGracePeriodSeconds` comfortably larger than `preStopSleepSeconds` plus your drain window. The validators require `preStopSleepSeconds < terminationGracePeriodSeconds` when both are greater than zero.

`preStopSleepSeconds > 0` renders `exec: ["/bin/sh", "-c", "sleep N"]`, so it needs a shell and a `sleep` binary in the image. Keep it `0` for distroless images and drain in-app instead.

### Session affinity

`sessionAffinity` defaults to `None`. A websocket TCP connection is already pinned to a pod for its lifetime, so affinity mainly affects reconnects. `ClientIP` can stick clients to a pod that is draining during a rollout, so enable it only when your app needs sticky reconnects.

### External traffic policy

`externalTrafficPolicy` is only meaningful for `NodePort` and `LoadBalancer` services. `Local` preserves the client source IP and avoids an extra hop, but it can drop connections when a node has no ready endpoints. Use it only with enough replicas to keep every node's endpoints populated.

### Load-balancer idle timeouts

Idle timeouts are set with cloud-specific annotations on the core Service:

```yaml
services:
  gateway:
    service:
      annotations:
        # AWS NLB
        service.beta.kubernetes.io/aws-load-balancer-connection-idle-timeout: "3600"
        # GCP (the timeout itself lives in the referenced BackendConfig)
        cloud.google.com/backend-config: '{"default": "gateway-idle"}'
```

### Deployment rollout strategy

`workload.strategy.type` selects the Deployment strategy and defaults to `RollingUpdate`.

*   `RollingUpdate` renders `strategy.type: RollingUpdate` with `rollingUpdate.maxUnavailable` and `rollingUpdate.maxSurge`. Those fields accept either an integer or a percentage string, matching the Kubernetes `Deployment` API. The chart intentionally does **not** compare `maxUnavailable` against `workload.replicas`: a value greater than the replica count is valid (Kubernetes simply takes every pod down at once), and percent strings have no fixed integer value to compare. The only availability constraint the chart validates is the `minAvailable`/`maxUnavailable` mutual exclusion on a PodDisruptionBudget (set one of them to `0`).
*   `Recreate` renders `strategy: { type: Recreate }` with no `rollingUpdate` block. Kubernetes terminates all old pods before creating new ones, so expect downtime; this fits single-replica workloads that cannot run two pods at once, such as `ReadWriteOnce` volumes. `maxUnavailable` and `maxSurge` apply only to `RollingUpdate`. Combining `type: Recreate` with non-default values (`maxUnavailable != 0` or `maxSurge != 1`) fails rendering instead of silently ignoring them. `Recreate` is Deployment-only; setting it on a Knative workload fails rendering.

### PodDisruptionBudget semantics

A PodDisruptionBudget governs **voluntary** evictions only, which means node drains and cluster upgrades. It does not govern rolling updates (those follow `workload.strategy`), and it does not stop a node failure or a crash from taking pods down.

A PDB cannot provide availability for a single replica. With `workload.replicas: 1`, `minAvailable: 1` (or `maxUnavailable: 0`) can block node drains and cluster upgrades indefinitely because evicting the only pod would violate the budget. Keep `podDisruptionBudget.enabled: false` for single-replica workloads unless blocking drains is intentional. The chart keeps `podDisruptionBudget.enabled` as the explicit opt-in/opt-out and never silently disables a user-enabled PDB; existing single-replica PDB configurations remain valid and documented here as a caveat.

### Limitations

*   `scaling.*` is Knative-only. It is ignored when `workload.type: Deployment`; use `workload.replicas` for the replica count.
*   `flagger.enabled` is not supported with `workload.type: Deployment` and fails rendering (the Canary class targets Knative Services).
*   A Kafka source `sink` cannot reference a Deployment-backed service, because a plain Kubernetes Service is not Knative-addressable. Point `kafka.sources.<key>.sink` at a Knative service.
*   The Kyverno scaling guardrails cover Knative Services only; they do not police Deployment-backed services.
*   Changing `nameOverride`, the map key, or switching `workload.type` on an existing release recreates or replaces resources. The Deployment's `selector` is immutable, so a rename cannot be applied in place.

## Kafka Event Sources (Map)

Each key in `kafka.sources:` defines a KafkaSource. The `sink` field must reference a valid key in the `services` map (validated at render time). When `kafka.broker.enabled: true`, sources sink to the Broker instead and must not set `sink`.

| Key | Description | Default |
|-----|-------------|---------|
| `kafka.sources.<key>.topic` | Kafka topic name. Optional; defaults to `events` when omitted | `"events"` |
| `kafka.sources.<key>.partitions` | Managed Kafka topic partitions when `kafka.cluster.topics.create` is true. An explicit value is preserved when entries share a topic | `kafka.cluster.topics.partitions` |
| `kafka.sources.<key>.sink` | **Required unless `kafka.broker.enabled` is true.** Key from the `services` map, or omit to sink to the Broker | — |
| `kafka.sources.<key>.consumerGroup` | Consumer group (defaults to source name) | `""` |
| `kafka.sources.<key>.bootstrapServers` | List of bootstrap servers (overrides `kafka.bootstrapServers`) | `[kafka.kafka.svc.cluster.local:9092]` |
| `kafka.sources.<key>.consumers` | Concurrent consumers per replica | `3` |
| `kafka.sources.<key>.initialOffset` | `latest` or `earliest` | `latest` |
| `kafka.sources.<key>.annotations` | String-valued annotations added to the KafkaSource metadata, merged over `global.annotations` (per-source keys win) | `{}` |
| `kafka.sources.<key>.delivery.retry` | Delivery retry count | `5` |
| `kafka.sources.<key>.delivery.backoffPolicy` | `linear` or `exponential` | `exponential` |
| `kafka.sources.<key>.delivery.backoffDelay` | Backoff delay (ISO 8601) | `PT1S` |
| `kafka.sources.<key>.dlq.enabled` | Enable Dead Letter Queue service | `true` |
| `kafka.sources.<key>.dlq.image` | DLQ container image | `event_display` |
| `kafka.sources.<key>.dlq.port` | DLQ container port | `8080` |
| `kafka.sources.<key>.dlq.env` | DLQ container environment (replaces the default `POD_NAME` / `POD_NAMESPACE` entries) | `POD_NAME`, `POD_NAMESPACE` |
| `kafka.sources.<key>.net.tls.enabled` | Enable TLS for the KafkaSource connection | `false` |
| `kafka.sources.<key>.net.tls.caCertSecret` | Secret containing the broker CA certificate | `""` |
| `kafka.sources.<key>.net.tls.caCertKey` | CA certificate key within the Secret | `ca.crt` |
| `kafka.sources.<key>.net.tls.certSecret` | Secret containing the optional client certificate for mTLS | `""` |
| `kafka.sources.<key>.net.tls.certKey` | Client certificate key within the Secret | `tls.crt` |
| `kafka.sources.<key>.net.tls.keySecret` | Secret containing the optional client private key for mTLS | `""` |
| `kafka.sources.<key>.net.tls.keyKey` | Client private key key within the Secret | `tls.key` |
| `kafka.sources.<key>.net.sasl.enabled` | Enable SASL for the KafkaSource connection | `false` |
| `kafka.sources.<key>.net.sasl.mechanism` | `PLAIN`, `SCRAM-SHA-256`, or `SCRAM-SHA-512` | `SCRAM-SHA-512` |
| `kafka.sources.<key>.net.sasl.userSecret` | Secret containing the SASL username | `""` |
| `kafka.sources.<key>.net.sasl.userKey` | Username key within the Secret | `user` |
| `kafka.sources.<key>.net.sasl.passwordSecret` | Secret containing the SASL password | `""` |
| `kafka.sources.<key>.net.sasl.passwordKey` | Password key within the Secret | `password` |

`kafka.sources.<key>.topic` is optional. When it is omitted the loader defaults the source to the `events` topic, so a minimal source only needs `sink` (or `kafka.broker.enabled: true`). An explicit `topic` always wins.

`kafka.sources.<key>.annotations` are applied to the rendered `KafkaSource` metadata and merged over `global.annotations` (per-source keys win). The value must be a map of string keys to string values: non-map annotations and non-string keys or values (booleans, numbers, lists, maps) fail rendering, and the values schema also requires string values. Quote numeric and boolean annotation values (for example `"1"` or `"true"`). Explicit `annotations: {}` renders no `metadata.annotations` map unless `global.annotations` is set. For example, Knative Eventing's KEDA autoscaler is configured with source annotations (requires KEDA and the `controller-autoscaler-keda: enabled` entry in the `config-kafka-features` ConfigMap):

```yaml
kafka:
  sources:
    events:
      topic: my-events
      sink: api
      annotations:
        autoscaling.eventing.knative.dev/min-scale: "1"
        autoscaling.eventing.knative.dev/max-scale: "10"
```
`kafka.sources.<key>.partitions` sets the partition count for the managed topic created for that source when `kafka.cluster.topics.create` is true; omitted values use `kafka.cluster.topics.partitions`. When multiple sources or bucket notifications resolve to the same topic, an explicit partition count is preserved regardless of entry order, and conflicting explicit values fail rendering with an error naming both paths. Source and notification partition counts and notification `consumers` must be integers `>= 1`.

`kafka.bootstrapServers` sets the default list for every `KafkaSource` and the Broker. A per-source `bootstrapServers` list, or `kafka.broker.config.bootstrapServers`, overrides it. Managed clusters ignore both and derive the bootstrap endpoint from the cluster (see below).

### TLS and SASL

`kafka.sources.<key>.net` renders the upstream Knative KafkaSource `spec.net` block. Only enabled sections render; an empty `net` block is never emitted.

*   **TLS + SASL (SASL_SSL):** set `net.tls.enabled` and `net.sasl.enabled`, provide `net.tls.caCertSecret` and the SASL user/password Secrets. Client certificate and key are optional.
*   **TLS only (server-authenticated):** set `net.tls.enabled` and `net.tls.caCertSecret`. `net.tls.certSecret` and `net.tls.keySecret` are optional, and must be set together to enable mTLS.
*   **SASL only:** set `net.sasl.enabled` and provide `userSecret` / `passwordSecret`; no TLS block renders.
*   The chart creates `<release>-<key>-kafka-sasl-type` with `saslType: <mechanism>` and references it from `spec.net.sasl.type`. Managed clusters also add the managed username to that Secret.
*   `net.sasl.mechanism` defaults to `SCRAM-SHA-512`; upstream defaults to `PLAIN` when the type is omitted.

### Kafka Broker and Triggers (Opt-In)

`kafka.broker.enabled: true` renders a `Broker` (`eventing.knative.dev/v1`, Kafka class) and a per-release `ConfigMap` containing `bootstrap.servers`, `default.topic.partitions`, and `default.topic.replication.factor`. KafkaSources and PingSources with no `sink` deliver to the Broker; setting `sink` while the broker is enabled fails rendering.

`kafka.triggers` maps trigger names to subscribers. Each entry requires `subscriber` (a key in `services`) and supports legacy `filter` attributes or modern `filters`, delivery settings, annotations, and an optional DLQ. The generated values table lists the `kafka.broker` surface; per-entry trigger fields are documented here because `kafka.triggers` ships empty.

When the Broker connects to an authenticated Kafka cluster, set `kafka.broker.config.authSecretName` to a Secret containing the keys expected by the Knative Kafka Broker: `sasl.mechanism`, `user`, `password`, `security.protocol`, and `ca.crt` when TLS is enabled.

### Managed Kafka (Opt-In)

Set `kafka.cluster.enabled: true` and choose `provider: strimzi` or `provider: redpanda` to render a managed Kafka cluster and derive the KafkaSource/Broker bootstrap endpoint. The chart renders CRs only; install the operator and CRDs separately.

*   **Strimzi:** renders `KafkaNodePool` + `Kafka`, and `KafkaTopic` / `KafkaUser` when `topics.create` / `auth.type: scram` are enabled. Requires Strimzi >= 1.0 and Kubernetes >= 1.32. `kafka.cluster.name` must be a DNS-1123 label of at most 47 characters so derived Service names stay within 63.
*   **Redpanda:** renders `Redpanda`, `Topic`, and `User`. Requires the Redpanda operator >= 26.2 and a user-supplied superuser Secret (`kafka.cluster.redpanda.sasl.secretRef`) for SCRAM.
*   **Topic ownership:** when `topics.create: true` (default), the chart owns the managed cluster's topic lifecycle for source topics, enabled bucket-notification topics, and `kafka.topics` publish topics. Enabling provider auto-create (`kafka.cluster.redpanda.extraClusterSpec.config.cluster.auto_create_topics_enabled` or `kafka.cluster.strimzi.extraSpec.kafka.config["auto.create.topics.enable"]`) fails rendering because it creates a second, unowned topic path and a redundant readiness gate. Set `topics.create: false` only when topics are pre-created or managed outside the chart; no topic CRs render, but publish-topic ACLs still apply and the topics must already exist.
*   **Bootstrap:** Strimzi `<cluster>-kafka-bootstrap.<namespace>.svc.<global.clusterDomain>:<plainPort|tlsPort>`; Redpanda `<cluster>.<namespace>.svc.<global.clusterDomain>:<tlsPort>`. The defaults are `9092` (plain) and `9093` (TLS), configurable through `kafka.cluster.listeners`.
*   **TLS:** with `kafka.cluster.tls.certManager.enabled: true` (opt-in; default `false`), the chart creates a self-signed Issuer, a CA Certificate, and a CA Issuer, then wires that issuer into Strimzi (`clusterCa.type: cert-manager`, plus `clientsCa.type: cert-manager` from the same CA Secret and Issuer when `clientAuth` is enabled) or Redpanda (`tls.certs.default.issuerRef`). Clients trust `<fullname>-kafka-ca` (`ca.crt`). With cert-manager disabled (the default), Strimzi uses `<cluster>-cluster-ca-cert` and Redpanda uses `<cluster>-default-cert`. `kafka.cluster.tls.certManager.clientAuth` requires `kafka.cluster.tls.enabled: true` and `certManager.enabled: true`, enables TLS client authentication on the managed listener (Redpanda `listeners.kafka.tls.requireClientAuth`, Strimzi `tls` listener authentication), and is not supported with Strimzi SCRAM authentication. Every source must set `net.tls.enabled: true` when `kafka.cluster.tls.enabled` is true; otherwise rendering fails.
*   **SASL:** set `kafka.sources.<key>.net.sasl.enabled: true` when `auth.type: scram`. The chart derives the per-source SASL type Secret and the managed user password Secret. Enabling SASL while `auth.type: none` fails rendering rather than producing dangling references.
*   **Explicit bootstrapServers:** setting a source or broker bootstrap server while the managed cluster is enabled fails rendering rather than silently overriding it.
*   **Replication:** topic/broker replication factors clamp to `min(replicas, 3)` for Strimzi and `1`/`3` for Redpanda. For Strimzi, a `kafka.topics.<key>.replicationFactor` whose clamped value is below the cluster's effective `min.insync.replicas` (`ksvc.kafkaMinInSyncReplicas`: 2 when `replicas >= 3`, otherwise 1, or an explicit positive `kafka.cluster.strimzi.extraSpec.kafka.config["min.insync.replicas"]` override, which is merged last into the Kafka spec and participates in validation) fails rendering so `acks=all` producers stay safe.
*   **Operators:** the chart never installs Strimzi, Redpanda, Knative, or their CRDs. `make install-strimzi-crds` and `make install-redpanda-crds` install CRDs only; `hack/install-strimzi-operator.sh` and `hack/install-redpanda-operator.sh` install the operators for Kind e2e.

#### Kafka Publish Topics (Opt-In)

`kafka.topics` declares chart-managed publish topics independently of `kafka.sources`. It requires `kafka.cluster.enabled: true`. Each entry supports:

| Key | Description | Default |
|-----|-------------|---------|
| `kafka.topics.<key>.topic` | Kafka topic name (raw length <= 249 characters for both providers), defaulting to the map key when omitted or explicitly empty. Map keys must be DNS-1123 labels. Redpanda topic names must be DNS-1123 subdomains. Strimzi raw topic names must use Kafka's allowed characters (ASCII letters, digits, `.`, `_`, `-`; not `.` or `..`) and are sanitized with `ksvc.kafkaTopicName`; the sanitized name must be a DNS-1123 subdomain (dot-separated labels of 1-63 lowercase alphanumeric/hyphen characters with hyphens only internally, max 253 characters total) | map key |
| `kafka.topics.<key>.partitions` | Partition count for the rendered topic resource (integer >= 1) | `kafka.cluster.topics.partitions` |
| `kafka.topics.<key>.replicationFactor` | Replication factor override (integer 1-16), clamped against `ksvc.kafkaTopicReplicationFactor`. For Strimzi, the clamped value must be at least the cluster's effective `min.insync.replicas` (`ksvc.kafkaMinInSyncReplicas`, e.g. 2 when `kafka.cluster.replicas >= 3`, or an explicit positive `kafka.cluster.strimzi.extraSpec.kafka.config["min.insync.replicas"]` override); Redpanda behavior is unchanged | existing replication clamp |

```yaml
kafka:
  cluster:
    enabled: true
    provider: strimzi
    auth:
      type: scram
    topics:
      create: true
      partitions: 3
  topics:
    outgoing-events:
      topic: outgoing-events
      partitions: 6
      replicationFactor: 2
  sources:
    incoming-events:
      topic: incoming-events
      sink: processor
      net:
        sasl:
          enabled: true
```

When `kafka.cluster.topics.create: true`, the chart renders one `KafkaTopic` (Strimzi) or `Topic` (Redpanda) per distinct source, enabled bucket-notification, and `kafka.topics` topic with the usual replication clamp and labels. Omitted or explicitly empty `kafka.topics.<key>.topic` values default to the map key before validation. When `kafka.cluster.topics.create: false`, no topic CRs render and the publish topics must pre-exist; provider auto-create overrides are still rejected while `create` is true. Validation rejects invalid map keys, non-map entries, non-string `topic` values, raw topic names longer than 249 characters (Kafka's topic-name limit), provider-invalid topic names (Redpanda names that are not valid DNS-1123 subdomains, and Strimzi names with characters outside Kafka's allowed set or that sanitize to invalid DNS-1123 subdomains), non-integer or out-of-range partition/replication values, Strimzi `replicationFactor` values below the cluster's effective `min.insync.replicas` (including an explicit `kafka.cluster.strimzi.extraSpec.kafka.config["min.insync.replicas"]` override) after clamping, duplicate `kafka.topics` declarations, and metadata-name collisions between derived source/notification topics and declared publish topics.

Managed-user ACLs are deduplicated per topic. Source topics keep `Read` and `Describe` on Strimzi (Redpanda already grants `Read`, `Describe`, and `Write` on source topics). Every `kafka.topics` publish topic grants `Write` and `Describe`; when a topic is both a source or notification topic and a publish topic, one ACL entry carries the union of required operations. Consumer-group ACLs are unchanged.

#### Managed Kafka install time and Helm wait surface

Managed Kafka is readiness-heavy. A Flux `HelmRelease` health-checks every resource in the release through kstatus, including custom resources, so the release does not become Ready until each of these gates is met:

| Resource | Rendered when | Readiness gate |
|----------|---------------|----------------|
| Redpanda or Kafka/KafkaNodePool | `kafka.cluster.enabled: true` | Cluster Ready |
| Topic or KafkaTopic | `kafka.cluster.topics.create: true` | Topic Ready |
| User or KafkaUser | `kafka.cluster.auth.type: scram` | User Ready |
| Broker | `kafka.broker.enabled: true` | Broker Ready |
| KafkaSource | Each `kafka.sources` entry | Source Ready |
| Trigger | Each `kafka.triggers` entry | Trigger Ready |
| Knative Service | Each `services` entry | Service Ready |

A cold cluster commonly takes several minutes to start the managed cluster and the dependent resources. Set the HelmRelease install and upgrade timeouts to at least `10m`; the HelmRelease default of `5m` can time out on a first install:

```yaml
spec:
  install:
    timeout: 10m
  upgrade:
    timeout: 10m
```

Helm's `--wait` behavior differs from Flux and does not reliably gate on custom-resource readiness, so verify the CR conditions separately when using Helm directly. To shorten the wait surface, disable unused optional resources (`kafka.broker.enabled`, `kafka.triggers`, and SCRAM authentication), or run the managed Kafka stack in its own HelmRelease and point the application release at it through `kafka.bootstrapServers`.

### Binding Services to Kafka

Services can opt into a `services.<key>.kafka` binding to receive Kafka
connection metadata, credentials, certificates, and topic names without
hand-writing `configMapKeyRef`/`secretKeyRef` entries. The binding is disabled
by default and works for both Knative Services and Deployment workloads.

```yaml
services:
  api:
    image:
      repository: ghcr.io/my-org/api
      tag: v1.0.0
    kafka:
      mode: env
      envNames:
        bootstrapServers: KAFKA_BOOTSTRAP_SERVERS
        securityProtocol: KAFKA_SECURITY_PROTOCOL
        topics:
          outgoing-events: KAFKA_TOPIC_OUTGOING_EVENTS
        sources:
          incoming-events: KAFKA_TOPIC_INCOMING_EVENTS
```

When at least one service binds, the chart renders a non-secret
`<release>-kafka-connection` ConfigMap containing `KAFKA_BOOTSTRAP_SERVERS`,
`KAFKA_SECURITY_PROTOCOL`, and, when enabled, `KAFKA_SASL_MECHANISM`,
`KAFKA_SSL_CA_CERT`, `KAFKA_SSL_CERT`, and `KAFKA_SSL_KEY` file locations.
When bound services resolve to different connections, additional services get
deterministic `<release>-<service-key>-kafka-connection` ConfigMaps. Set
`configMapName` to reference an existing external ConfigMap instead; metadata
overrides cannot be combined with `configMapName`.

**Derivation and overrides.** With `kafka.cluster.enabled: true`, the binding
derives the bootstrap endpoint, security protocol (`PLAINTEXT`, `SSL`,
`SASL_PLAINTEXT`, or `SASL_SSL`), CA/client certificate Secrets, and managed
SCRAM credentials from the Strimzi or Redpanda cluster configuration. With the
cluster disabled, it uses `kafka.bootstrapServers` and any explicit binding
overrides. `bootstrapServers` (list or comma-separated string),
`securityProtocol`, `tls.*`, and `sasl.*` overrides must agree with the
managed cluster when enabled; contradictory values fail rendering instead of
silently overriding the cluster. External `tls.enabled: true` requires
`tls.caCertSecret` (`tls.caCertKey`, default `ca.crt`); optional client
credentials use paired `tls.certSecret`/`tls.keySecret` (`tls.certKey`,
`tls.keyKey`). External `sasl.enabled: true` requires `sasl.userSecret` and
`sasl.passwordSecret` with optional key overrides (`user`, `password`) and
`sasl.mechanism` (`PLAINTEXT`/`PLAIN`, `SCRAM-SHA-256`, or `SCRAM-SHA-512`,
default `SCRAM-SHA-512`).

**Credentials and certificates.** Credentials are never copied into values or
the ConfigMap: SASL username/password variables reference Secrets via
`secretKeyRef`. Managed SCRAM renders `<release>-kafka-binding-auth` for the
username and references the managed `<release>-kafka-user` password Secret.
TLS Secrets are mounted read-only at `/etc/ssl/kafka/ca`,
`/etc/ssl/kafka/client-cert`, and `/etc/ssl/kafka/client-key`; the
corresponding `KAFKA_SSL_*` variables contain those file paths.

**Env mapping and topics.** `mode: env` (default) injects variables named by
`envNames`; setting a target to `""` skips it. Defaults are
`KAFKA_BOOTSTRAP_SERVERS`, `KAFKA_SECURITY_PROTOCOL`,
`KAFKA_SASL_MECHANISM`, `KAFKA_SASL_USERNAME`, `KAFKA_SASL_PASSWORD`,
`KAFKA_SSL_CA_CERT`, `KAFKA_SSL_CERT`, and `KAFKA_SSL_KEY`. `envNames.topics`
maps keys from `kafka.topics` to environment variable names, and
`envNames.sources` maps keys from `kafka.sources` that sink to the bound
service to environment variable names; both emit the resolved topic name as a
literal env value in deterministic key order. Unknown topic/source keys and
sources that do not sink to the service fail rendering. `mode: envFrom` adds
the connection ConfigMap and SCRAM credential Secrets to `envFrom` (deduplicating
existing refs); topic variables and TLS mounts still apply. Generated env
variables are prepended so existing `services.<key>.env` entries can reference
them via `$(VAR)`, and an existing `env` entry with the same target name wins.

### Schema Registry (Opt-In, Experimental)

Phase 1 supports an external/existing schema registry such as Apicurio Registry or Redpanda's built-in schema registry. The chart does not deploy a registry; it renders one `<release>-schema-registry-connection` `ConfigMap` with non-secret connection metadata and existing-Secret references. External registry use does not require `kafka.cluster.enabled: true`.

Set `kafka.schemaRegistry.enabled: true` and provide `endpoint`:

```yaml
kafka:
  schemaRegistry:
    enabled: true
    endpoint: https://schema-registry.example.svc.cluster.local:8443/apis/registry/v3
    compatibility: BACKWARD
    auth:
      enabled: true
      existingSecret:
        name: schema-registry-auth
      tokenKey: token
    tls:
      enabled: true
      caCertSecret: schema-registry-ca
      caCertKey: ca.crt
      certSecret: schema-registry-client-tls
      certKey: tls.crt
      keySecret: schema-registry-client-tls
      keyKey: tls.key
```

*   `endpoint` is required when enabled and must be an `http://` or `https://` URL with a host and an optional port between 1 and 65535.
*   `compatibility` accepts the Confluent-compatible modes `BACKWARD`, `BACKWARD_TRANSITIVE`, `FORWARD`, `FORWARD_TRANSITIVE`, `FULL`, `FULL_TRANSITIVE`, and `NONE` (default `BACKWARD`).
*   Auth is bearer-token only by reference: `auth.enabled: true` requires `auth.existingSecret.name` (a valid Kubernetes Secret name: DNS-1123 subdomain, each dot-separated label 1-63 characters, max 253 total) and a non-empty, valid `auth.tokenKey` (default `token`). Inline credentials are not accepted or rendered.
*   TLS references use the same naming as `kafka.sources.*.net.tls`: `caCertSecret`/`caCertKey` (default `ca.crt`), `certSecret`/`certKey` (default `tls.crt`), and `keySecret`/`keyKey` (default `tls.key`). Client `certSecret` and `keySecret` must be provided together as a pair. A key is validated only when its paired Secret reference is set, so `tls.enabled: true` with no references requires no keys; any referenced Secret names and keys must be valid Kubernetes names/keys. `kafka.schemaRegistry`, `auth`, `tls`, and `auth.existingSecret` must be maps and accept only their documented fields; unknown keys (including inline credentials such as `auth.username`/`auth.password`) fail rendering.
*   The ConfigMap always sets `endpoint` and `compatibility`. When auth is enabled it adds `auth.existingSecret.name` and `auth.tokenKey`; when TLS is enabled it adds `tls.caCertSecret`/`tls.caCertKey`, `tls.certSecret`/`tls.certKey`, and `tls.keySecret`/`tls.keyKey` for the references that are set. No credential values are copied into the ConfigMap, and disabled sections render nothing.
*   When `kafka.schemaRegistry.enabled` is false or unset, no ConfigMap is rendered and existing output is unchanged.

Managed registry deployment (for example Redpanda's built-in registry or an Apicurio Registry) and automatic service-level binding to the connection ConfigMap are documented follow-ups.

## PingSource Event Sources (Map)

Each key in `pingsources:` defines a PingSource. When `kafka.broker.enabled: true`, every PingSource sinks to the Kafka Broker and must omit `sink`; Triggers then route the events to services. Otherwise `sink` must reference a valid key in the `services` map (validated at render time).

| Key | Description | Default |
|-----|-------------|---------|
| `pingsources.<key>.schedule` | Cron schedule for the emitted event | `"0 * * * *"` |
| `pingsources.<key>.timezone` | IANA time zone for the schedule | `"UTC"` |
| `pingsources.<key>.data` | CloudEvent payload | `""` |
| `pingsources.<key>.contentType` | Payload content type | `"application/json"` |
| `pingsources.<key>.sink` | Key from the `services` map. **Required unless `kafka.broker.enabled` is true**; must be omitted when the Broker is enabled | — |
| `pingsources.<key>.ceOverrides.extensions` | Map of custom CloudEvent extension attributes (never `type`) | `{}` |

Each entry renders a PingSource named `<release>-<key>-ping-source`. Every event has the fixed CloudEvent type `dev.knative.sources.ping`. `ceOverrides.extensions` can add or override extension attributes, but it cannot change `type`; the validator rejects a `type` key there.

The chart defaults differ from the Knative API defaults: the chart uses `0 * * * *` (hourly) and `UTC`, while the Knative API defaults to `* * * * *` (every minute) and the cluster's system time zone. Set `schedule` and `timezone` explicitly if you depend on the API defaults.

Without a Broker, the sink is rendered as a Knative Service `ref` with no path, so events are delivered to the service's root path (`/`). There is no per-entry sink path option; serve the handler at `/` or route to it from there. With a Broker, the sink is the chart's Kafka Broker (`<release>-kafka-broker`) and events follow the same Broker/Trigger path as `kafka.sources`.

```yaml
# Direct service sink (no Broker)
pingsources:
  scheduled:
    schedule: "0 * * * *"
    timezone: "UTC"
    data: '{"hello":"world"}'
    contentType: application/json
    sink: api
    ceOverrides:
      extensions:
        my-extension: value
```

```yaml
# Kafka Broker sink: omit sink and route with a Trigger
kafka:
  broker:
    enabled: true
  triggers:
    scheduled:
      subscriber: api
      filter:
        type: dev.knative.sources.ping
pingsources:
  scheduled:
    schedule: "0 * * * *"
    timezone: "UTC"
    data: '{"hello":"world"}'
```

## Object Buckets (Ceph RGW)

The chart can provision S3 buckets on Ceph RGW (or any object store fronted by `lib-bucket-provisioner`) so applications, Postgres backups, and Dragonfly snapshots can share object storage with no hand-created credential Secrets. Declare buckets in a top-level `objectBuckets` map; the chart renders one `ObjectBucketClaim` per entry and wires any consumer that references it. The feature is off by default: leave `objectBuckets` empty and rendering is unchanged.

The chart references an existing StorageClass by name. It never renders a StorageClass.

### Prerequisites

*   The `lib-bucket-provisioner` CRDs. Install them with `make install-object-bucket` (the target installs the `ObjectBucketClaim` and `ObjectBucket` CRDs).
*   For bucket notifications, the Rook notification CRDs. Install them with `make install-rook-crds` (the target installs the Rook CRD bundle, including `CephBucketTopic` and `CephBucketNotification`).
*   For bucket notifications, Knative Eventing core and the Knative Eventing Kafka `KafkaSource` CRD and controller, because each enabled notification renders a `KafkaSource` that sinks directly to its service. Install Eventing core with `hack/install-eventing-core.sh`; install the `KafkaSource` CRD with `make install-kafka` and the controller and conversion webhook with `hack/install-kafka-source-controller.sh`.
*   An existing bucket StorageClass for your object store. For Rook/Ceph it looks like this:

    ```yaml
    apiVersion: storage.k8s.io/v1
    kind: StorageClass
    metadata:
      name: ceph-bucket
    provisioner: rook-ceph.ceph.rook.io/bucket
    reclaimPolicy: Retain
    parameters:
      objectStoreName: ceph-objectstore
      objectStoreNamespace: rook-ceph
    ```

    The provisioner is `<objectStoreNamespace>.ceph.rook.io/bucket` (here `rook-ceph.ceph.rook.io/bucket`), and `objectStoreName`/`objectStoreNamespace` identify the CephObjectStore. The chart uses `metadata.name` only.
*   An RGW endpoint URL reachable from the cluster, for example `http://rook-ceph-rgw-ceph-objectstore.rook-ceph.svc:80`. Set it as `endpointURL` on the bucket entry.

### Bucket values

Each key under `objectBuckets` defines one bucket:

| Key | Description | Default |
|-----|-------------|---------|
| `objectBuckets.<key>.storageClassName` | **Required.** Name of an existing bucket StorageClass | *(required)* |
| `objectBuckets.<key>.bucketName` | S3 bucket name. Immutable once the claim binds | `<release>-<key>` (sanitized) |
| `objectBuckets.<key>.endpointURL` | Full endpoint URL. CNPG uses it literally; Dragonfly derives the host and `--s3_use_https` from the scheme | `""` |
| `objectBuckets.<key>.region` | Injected as `AWS_REGION` for Dragonfly S3 snapshots; ignored on the Postgres path | `""` |
| `objectBuckets.<key>.objectStore.name` | Rook `CephObjectStore` name. Required when notifications are enabled | `""` |
| `objectBuckets.<key>.objectStore.namespace` | Namespace of the Rook `CephObjectStore`. Required when notifications are enabled | `""` |
| `objectBuckets.<key>.notifications` | Map of bucket notifications keyed by `put`, `post`, `copy`, `multipart`, `delete`, or `delete-marker` | `{}` |

```yaml
objectBuckets:
  postgres-backups:
    storageClassName: ceph-bucket
    endpointURL: http://rook-ceph-rgw-ceph-objectstore.rook-ceph.svc:80
  dragonfly-snapshots:
    storageClassName: ceph-bucket
    endpointURL: http://rook-ceph-rgw-ceph-objectstore.rook-ceph.svc:80
    region: us-east-1
```

### PostgreSQL backups

Reference a bucket from `postgres.backup.objectStore.bucketRef`:

```yaml
postgres:
  enabled: true
  backup:
    enabled: true
    objectStore:
      bucketRef: postgres-backups
```

When `bucketRef` is set the chart derives:

*   `destinationPath`, defaulting to `s3://<bucketName>/`. An explicit `destinationPath` wins.
*   `endpointURL`, defaulting to the bucket entry's `endpointURL`. An explicit `endpointURL` wins.
*   `s3Credentials`, defaulting to the claim-named Secret with keys `AWS_ACCESS_KEY_ID` and `AWS_SECRET_ACCESS_KEY`.

If any `s3Credentials` field is set explicitly (`secretName`, `accessKeyIdKey`, or `secretAccessKeyKey`), the whole `s3Credentials` object is treated as consumer-owned and nothing is derived from the bucket. That keeps credentials from being mixed. Manual external-S3 setups (an explicit `endpointURL`, `destinationPath`, and `s3Credentials`) keep working exactly as before whenever `bucketRef` is unset.

The bucket entry's `region` is not used on this path.

### Dragonfly snapshots

Reference a bucket from `dragonfly.snapshot.bucketRef`:

```yaml
dragonfly:
  enabled: true
  snapshot:
    enabled: true
    bucketRef: dragonfly-snapshots
```

When `bucketRef` is set the chart derives:

*   `dir`, defaulting to `s3://<bucketName>/`. An explicit `dir` wins.
*   `--s3_endpoint=<host:port>` with the URL scheme stripped (Dragonfly v1.21.x needs a scheme-less endpoint).
*   `--s3_use_https=true|false`, from the endpoint scheme (`https://` gives `true`, `http://` gives `false`).
*   env `AWS_ACCESS_KEY_ID` and `AWS_SECRET_ACCESS_KEY` as `secretKeyRef`s to the claim-named Secret, plus `AWS_REGION` from the entry's `region` when it is set.

`bucketRef` and `existingPersistentVolumeClaimName` are mutually exclusive. User-supplied `dragonfly.env` entries and `dragonfly.args` flags are never duplicated: the chart appends a derived item only when no entry with the same name or flag is present.

### Using a bucket from an application

Each `ObjectBucketClaim` makes the provisioner create, in the release namespace, a Secret and a ConfigMap named after the claim (`<release>-<key>`):

*   Secret keys: `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`
*   ConfigMap keys: `BUCKET_HOST`, `BUCKET_PORT`, `BUCKET_NAME`

Bind a bucket to a service from `services.<key>.objectBuckets`. The default `envFrom` mode injects both the Secret and the ConfigMap:

```yaml
services:
  api:
    objectBuckets:
      uploads: {}
```

Use `configMapName` and `secretName` to reference differently named objects (they must already exist):

```yaml
services:
  api:
    objectBuckets:
      uploads:
        mode: envFrom
        configMapName: my-bucket-config
        secretName: my-bucket-secret
```

Use `mode: env` to inject individual variables with names you choose. The source keys are fixed, and any target left empty is skipped:

```yaml
services:
  api:
    objectBuckets:
      uploads:
        mode: env
        envNames:
          bucketName: S3_BUCKET          # from BUCKET_NAME
          bucketHost: S3_HOST            # from BUCKET_HOST
          bucketPort: S3_PORT            # from BUCKET_PORT
          accessKeyId: S3_ACCESS_KEY_ID  # from AWS_ACCESS_KEY_ID
          secretAccessKey: S3_SECRET_ACCESS_KEY
```

The defaults are the source key names (`BUCKET_NAME`, `BUCKET_HOST`, `BUCKET_PORT`, `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`). The binding only references the claim's Secret/ConfigMap; it does not create or copy credentials. Pods can remain in `CreateContainerConfigError` until the provisioner finishes creating the claim Secret/ConfigMap. A service's existing `env` entry wins when it uses the same target name as a generated entry.

The existing `envFrom`/`volumes` passthrough remains available when you need a volume mount or a different composition:

```yaml
services:
  api:
    envFrom:
      - secretRef:
          name: test-postgres-only-postgres-backups
      - configMapRef:
          name: test-postgres-only-postgres-backups
    volumes:
      - name: bucket-creds
        secret:
          secretName: test-postgres-only-postgres-backups
```

### Bucket notifications (Kafka)

Bucket notifications publish S3 events to the chart-managed Kafka cluster. Set
`notifications.enabled: true`; `put` and `delete` are enabled by default and the
remaining events are opt-in.

Requirements:

*   `kafka.cluster.enabled: true`
*   `objectBuckets.<key>.objectStore.name` and `.namespace`
*   Knative Eventing Kafka `KafkaSource` CRD and controller; every enabled
    notification renders a `KafkaSource` and requires a `sink` service.
*   Rook >= 1.17 for bucket notifications; Rook >= 1.18 for authenticated
    notifications (`userSecretRef`/`passwordSecretRef`).
*   For authenticated notifications, `kafka.cluster.auth.type: scram`. For TLS,
    `kafka.cluster.tls.enabled: true`.
*   `kafka.cluster.topics.create: true`, or pre-create the notification topics
    and ACLs (or allow provider auto-create) when it is false.

Kafka auth/TLS settings can be set once under `notifications` and overridden per
event:

| Field | Description |
|-------|-------------|
| `mechanism` | `PLAIN`, `SCRAM-SHA-256`, or `SCRAM-SHA-512`. Defaults to `SCRAM-SHA-512` when managed SCRAM is enabled. Managed Strimzi listeners only accept `SCRAM-SHA-512`. |
| `userSecretRef` | `{name, key}` SecretKeySelector override for the Kafka username. Defaults to the chart-rendered Secret `<fullname>-object-bucket-kafka-auth` with key `user`. |
| `passwordSecretRef` | `{name, key}` SecretKeySelector override for the Kafka password. Defaults to the managed `KafkaUser`/`User` password Secret with key `password`. |
| `useSSL` | Defaults to `kafka.cluster.tls.enabled`. Redpanda with TLS enabled only exposes the TLS listener, so `false` is rejected there. |
| `disableVerifySSL` | Defaults to `true` when `useSSL: true`. Rook's `CephBucketTopic` Kafka endpoint has no CA reference, so the RGW client cannot be given the chart CA. Set it to `false` only when the RGW pods already trust the Kafka CA. |

The chart derives the managed username and password from the managed
`KafkaUser`/`User`. The chart-managed Strimzi listener is fixed to
`SCRAM-SHA-512`; to use `PLAIN` or `SCRAM-SHA-256`, use `kafka.cluster.provider:
redpanda` and set both `userSecretRef` and `passwordSecretRef` to Secrets for a
user you manage. The chart will not mix custom references with the managed
SCRAM-SHA-512 user.

mTLS is not supported for bucket notifications because Rook's Kafka endpoint has
no client-certificate or key references.

> [!WARNING]
> With `useSSL: false`, Kafka credentials cross the RGW API in cleartext. Ceph
> rejects topic creation unless RGW runs with
> `rgw_allow_notification_secrets_in_cleartext=true`. Prefer TLS. Some Ceph
> images also ship an older librdkafka that fails SCRAM against Kafka 4.x;
> verify the RGW image against the broker version before relying on
> authenticated notifications in production.

This authenticated/TLS path is **Experimental** until it has live e2e coverage.

```yaml
objectBuckets:
  uploads:
    storageClassName: ceph-bucket
    endpointURL: http://rook-ceph-rgw-ceph-objectstore.rook-ceph.svc:80
    objectStore:
      name: ceph-objectstore
      namespace: rook-ceph
    notifications:
      enabled: true
      events:
        put:
          enabled: true
          partitions: 6
          prefix: uploads/
          sink: api
        delete:
          enabled: true
          partitions: 1
          suffix: .log
          sink: audit

kafka:
  cluster:
    enabled: true
    provider: strimzi
```

Each enabled event creates its own queue and consumer path:

*   `partitions` — Kafka topic partitions (default `kafka.cluster.topics.partitions`).
*   `consumers` — Concurrent consumers per replica on the synthetic `KafkaSource` (default `1`; must be an integer `>= 1`).
*   `prefix` / `suffix` — S3 key filters, mapped to `keyFilters`.
*   `sink` — services key that receives the event (default `notifications.sink`).
*   `topicNameTemplate` — supports `{release}`, `{bucket}`, `{event}`, and
    `{namespace}`; defaults to `{release}-{bucket}-{event}`. `topicName` is a
    literal override.
*   `delivery` — Delivery settings forwarded to the synthetic `KafkaSource`
    (`retry`, `backoffPolicy`, `backoffDelay`). Defaults to `retry: 5`,
    `backoffPolicy: exponential`, and `backoffDelay: PT1S`; setting one field
    overrides only that field.
*   `dlq` — Dead-letter queue settings forwarded to the synthetic `KafkaSource`
    and its DLQ Service (`enabled`, `image`, `port`, `env`, `scaling`,
    `resources`). `dlq.enabled` defaults to `false`. When enabled, the chart
    renders a DLQ Knative Service named `<fullname>-s3-<bucket>-<event>-dlq`
    (hash-truncated when longer than 63 characters) and wires it as
    `spec.delivery.deadLetterSink.ref.name`; the container defaults to the
    `event_display` image, port `8080`, and `minScale: 0` / `maxScale: 2`.
*   `persistent`, `opaqueData`, `ackLevel` — passed to `CephBucketTopic`.
*   `filter` — full Rook filter (`keyFilters`, `metadataFilters`, `tagFilters`).

For every enabled event the chart creates a `CephBucketTopic`, a
`CephBucketNotification`, a per-event Kafka topic, and a `KafkaSource` that sinks
directly to `sink`:

| Key | S3 event |
|-----|----------|
| `put` | `s3:ObjectCreated:Put` |
| `post` | `s3:ObjectCreated:Post` |
| `copy` | `s3:ObjectCreated:Copy` |
| `multipart` | `s3:ObjectCreated:CompleteMultipartUpload` |
| `delete` | `s3:ObjectRemoved:Delete` |
| `delete-marker` | `s3:ObjectRemoved:DeleteMarkerCreated` |

The `CephBucketNotification` name follows `<release>-<bucket>-<event>`, but Rook
associates it with the bucket through a `bucket-notification-<name>` label on the
`ObjectBucketClaim`. Kubernetes limits that label key to 63 characters, leaving
43 for the name. When the derived name is longer, the chart truncates it and
appends a short hash (for example `test-object-bucket-notifications-u-68da0a84`)
so the label stays valid and notifications remain unique. The topic name is not
shortened by that label rule; `topicNameTemplate`/`topicName` control it.

The legacy shape (`notifications.put.enabled: true` without `events`) is still
accepted and is merged with `events`.

#### Strimzi SCRAM + TLS

```yaml
objectBuckets:
  uploads:
    storageClassName: ceph-bucket
    objectStore:
      name: ceph-objectstore
      namespace: rook-ceph
    notifications:
      enabled: true
      sink: api
      events:
        put:
          enabled: true
          useSSL: true
          disableVerifySSL: true

kafka:
  cluster:
    enabled: true
    provider: strimzi
    auth:
      type: scram
    tls:
      enabled: true
      certManager:
        # Native provider CA is the default. Set enabled: true to use the
        # chart-managed cert-manager chain instead.
        enabled: false
```

The chart creates the managed `KafkaUser` with `Write` and `Describe` ACLs on
every notification topic, renders the username Secret, and references the
managed password Secret from the `CephBucketTopic`.

#### Redpanda SCRAM + TLS

```yaml
objectBuckets:
  uploads:
    storageClassName: ceph-bucket
    objectStore:
      name: ceph-objectstore
      namespace: rook-ceph
    notifications:
      enabled: true
      sink: api
      events:
        put:
          enabled: true
          useSSL: true
          disableVerifySSL: true

kafka:
  cluster:
    enabled: true
    provider: redpanda
    auth:
      type: scram
    tls:
      enabled: true
    redpanda:
      sasl:
        secretRef: redpanda-superusers
```

With `kafka.cluster.tls.certManager.enabled: false` (the default), Redpanda
uses its operator-generated default certificate (`<cluster>-default-cert`);
enable `certManager.enabled` to have the chart manage the CA chain. The
Redpanda operator creates/adopts the per-user password Secret; the `users.txt`
superuser Secret is separate and is still required for cluster administration.

Ceph RGW does not emit read/GET events, and overwriting an object is reported as `s3:ObjectCreated:Put` (the same event as a new write). Use `put` for both creates and overwrites.

### Warnings

*   **Deletion risk.** The referenced StorageClass's `reclaimPolicy` governs the bucket. With `reclaimPolicy: Delete`, `helm uninstall` deletes the bucket and its backups. Prefer `Retain` for backup buckets.
*   **Unique, immutable names.** Bucket names are unique per object store across all namespaces, and `bucketName` is immutable once the claim binds. Set an explicit `bucketName` when several releases share one object store.
*   **Cost.** Provisioned buckets consume real RGW capacity and egress.
*   **Secret scope.** The claim Secret is a plain namespaced Secret. Anyone who can read the namespace can read it, and there is no External Secrets Operator integration.
*   **Separate app and backup buckets.** An app binding receives the bucket's full credentials. Use a dedicated bucket for application data instead of sharing a Postgres backup or Dragonfly snapshot bucket.

### Switching from minio/rustfs

Drop the manual endpoint and credential Secret and point at a bucket instead. Before:

```yaml
postgres:
  enabled: true
  backup:
    enabled: true
    objectStore:
      destinationPath: s3://postgres-backups/
      endpointURL: http://minio.minio.svc:9000
      s3Credentials:
        secretName: postgres-backup-storage
        accessKeyIdKey: ACCESS_KEY_ID
        secretAccessKeyKey: ACCESS_SECRET_KEY
```

After (this is `examples/postgres-only/values.yaml`):

```yaml
objectBuckets:
  postgres-backups:
    storageClassName: "ceph-bucket"
    endpointURL: "http://rook-ceph-rgw-ceph-objectstore.rook-ceph.svc:80"

postgres:
  enabled: true
  version: "16"
  instances: 2
  storage:
    size: "100Gi"
    storageClassName: "standard"
  backup:
    enabled: true
    schedule: "0 3 * * *"
    retentionPolicy: "14d"
    objectStore:
      bucketRef: "postgres-backups"
  monitoring:
    enabled: true
```

## PostgreSQL Monitoring

When `postgres.enabled` and `postgres.monitoring.enabled` are true, the chart renders a `PodMonitor` and a `PrometheusRule`. Their discovery labels and scrape settings are values so they can match the Prometheus Operator installation:

```yaml
postgres:
  monitoring:
    podMonitor:
      labels:
        release: prometheus       # must match podMonitorSelector
      interval: 30s
      scrapeTimeout: 10s
      path: /metrics
      scheme: http
    prometheusRule:
      labels:
        prometheus: kube-prometheus # must match ruleSelector
      interval: 30s
```

The chart labels are always applied; entries under `labels` are merged over them.

## Kyverno Admission Policies (Opt-In)

The chart can render three Kyverno `NamespacedValidatingPolicy` resources that act as a defense-in-depth admission guardrail on top of the render-time validators above. They are disabled by default; enable them with:

```yaml
kyverno:
  enabled: true
  scaling:
    enabled: true
```

Policies render into the release namespace (`metadata.namespace: <Release.Namespace>`) and, being namespaced Kyverno policies, apply to **all** matching resources in that namespace — not only the resources created by this release. Each policy sets `failurePolicy: Fail` and targets one resource type: Knative Services (`serving.knative.dev/v1` — scaling annotations, `containerConcurrency`, `timeoutSeconds`), CNPG Clusters (`postgresql.cnpg.io/v1` — `spec.instances` 1–16), and Dragonfly instances (`dragonflydb.io/v1alpha1` — `spec.replicas` 1–16 and PDB bounds).

`validationActions` controls enforcement: `Deny` (default) blocks non-compliant requests; `Audit` only records them. The policy `apiVersion` defaults to `policies.kyverno.io/v1beta1` (Kyverno >= 1.16); set it to `policies.kyverno.io/v1` on Kyverno >= 1.17.

The relevant values (`kyverno.enabled`, `kyverno.scaling.enabled`, `kyverno.scaling.apiVersion`, `kyverno.scaling.validationActions`) are listed in the generated values table above.

## Apache Gravitino + Iceberg REST Catalog (Experimental)

`lakehouse.gravitino.enabled: true` renders an Apache Gravitino `Deployment` (`apache/gravitino:2.0.0` by default), a `Service`, a server configuration `ConfigMap` (`<release>-gravitino-config`), a connection metadata `ConfigMap` (`<release>-gravitino-connection`), and an optional `PodDisruptionBudget`. The image runs the Gravitino main server on `port` (default `8090`) and the embedded Iceberg REST auxiliary service on `iceberg.port` (default `9001`). The REST endpoint is `http://<release>-gravitino.<namespace>.svc.<global.clusterDomain>:<iceberg.port>/iceberg`, exposed in the connection ConfigMap as `data.uri` along with `data.catalog` and `data.warehouse`.

### Prerequisites

*   An external PostgreSQL or MySQL database and credentials for Gravitino's own relational metastore (`metastore.jdbcUrl`, `metastore.userSecretRef`, `metastore.passwordSecretRef`). The chart does not create databases, users, or CNPG resources in this first cut.
*   An external PostgreSQL or MySQL database and credentials for the Iceberg JDBC catalog backend (`iceberg.jdbc.url`, `iceberg.jdbc.userSecretRef`, `iceberg.jdbc.passwordSecretRef`). The chart requires PostgreSQL (`jdbc:postgresql://...`) or MySQL (`jdbc:mysql://...`) URLs so it can select the matching bundled JDBC driver.
*   An existing `objectBuckets` entry for the S3 warehouse. `iceberg.warehouse.bucketRef` is required when enabled and must name a key in `objectBuckets`. The bucket's provisioner-created Secret supplies `AWS_ACCESS_KEY_ID` and `AWS_SECRET_ACCESS_KEY` through `secretKeyRef`; never put credentials in values or ConfigMaps.
*   The provider/CRDs for `ObjectBucketClaim` if the referenced bucket is chart-managed.

### Configuration and credential wiring

```yaml
objectBuckets:
  lakehouse:
    storageClassName: ceph-bucket
    endpointURL: http://rook-ceph-rgw-ceph-objectstore.rook-ceph.svc:80
    region: us-east-1

lakehouse:
  gravitino:
    enabled: true
    metastore:
      jdbcUrl: jdbc:postgresql://postgresql.example:5432/gravitino
      userSecretRef: { name: gravitino-metastore-jdbc, key: username }
      passwordSecretRef: { name: gravitino-metastore-jdbc, key: password }
    iceberg:
      catalogName: lakehouse
      jdbc:
        url: jdbc:postgresql://postgresql.example:5432/gravitino_iceberg
        userSecretRef: { name: gravitino-iceberg-jdbc, key: username }
        passwordSecretRef: { name: gravitino-iceberg-jdbc, key: password }
      warehouse:
        bucketRef: lakehouse
        path: warehouse          # optional; joined under s3://<bucketName>/
        pathStyleAccess: true
        # endpointURL and region optionally override the bucket entry
```

The server ConfigMap contains only non-secret Gravitino properties (`gravitino.conf`). Credentials are injected as environment variables via `secretKeyRef` and merged by the pinned image's `rewrite_gravitino_server_config.py` at startup. The connection ConfigMap publishes `uri`, `catalog`, and `warehouse`; it contains no credentials.

The S3 warehouse derives the bucket name from the referenced `objectBuckets` entry (default `<release>-<bucket-key>`, or an explicit `bucketName`), the default URI `s3://<bucketName>/` (optionally joined with `warehouse.path`), plus the effective endpoint URL and region from `warehouse.endpointURL`/`warehouse.region` or the bucket entry. The chart maps the claim Secret's `AWS_ACCESS_KEY_ID`/`AWS_SECRET_ACCESS_KEY` to Gravitino's S3 settings and enables `s3-path-style-access` by default for RGW-compatible stores.

Probes default to the upstream Gravitino health endpoints `GET /api/health/live` and `GET /api/health/ready` on the main server port. Container security defaults to non-root, read-only root filesystem, no privilege escalation, dropped capabilities, and a runtime-default seccomp profile; writable `/tmp` storage holds generated config, logs, and Gravitino working files.

### Authentication and limitations

*   **Iceberg REST authentication:** `iceberg.auth.enabled` / `iceberg.auth.existingSecret` are reserved in the values schema but **unsupported** in this first cut. Pinned Gravitino 2.0.0 has no Secret-backed client-auth property in `gravitino.conf` that can be wired cleanly via `secretKeyRef`, so setting them fails rendering with a clear error rather than embedding credentials. The Iceberg REST endpoint inherits Gravitino server authentication defaults; restrict exposure to trusted networks until server authentication support is added.
*   **External metadata stores only:** neither the Gravitino metastore nor the Iceberg JDBC catalog is provisioned by the chart. No database/role creation or CNPG integration is included.
*   **No service binding yet:** the connection ConfigMap is published for future consumers; binding services to it is tracked in issue #168 and is not part of this first cut.
*   **Bucket credential lifecycle:** the `objectBuckets` claim Secret must exist before the Gravitino pod starts; pods remain in `CreateContainerConfigError` until the provisioner finishes creating it.
*   **Storage drivers:** the chart passes the image's absolute `/opt/gravitino/jdbc-drivers`, `/opt/gravitino/iceberg-bundles`, `/opt/gravitino/iceberg-rest-server/libs`, and `/opt/gravitino/iceberg-rest-server/conf` directories on the classpath; custom drivers/bundles require an extended image.

## Migration from v0.1.x

> For upgrades from 0.5.0 onward, use the [migration guide](../../../MIGRATION.md). The section below only covers the older v0.1.x -> v0.2.0 layout.

v0.2.0 is a **breaking change**. The `knativeService:` and top-level `flagger:` / `kafka:` keys have been replaced.

### Key changes

| v0.1.x | v0.2.0 |
|--------|--------|
| `knativeService.image.repository` | `services.<key>.image.repository` |
| `knativeService.scaling.*` | `services.<key>.scaling.*` |
| `flagger.enabled` | `services.<key>.flagger.enabled` |
| `kafka.enabled` | Remove — presence of `kafka.sources` entries enables Kafka |
| `kafka.source.topic` | `kafka.sources.<key>.topic` |
| `kafka.source.sink` (implicit) | `kafka.sources.<key>.sink` (explicit, validated) |

### Migration steps

1. Replace `knativeService:` with a named entry under `services:`:
   ```yaml
   # Before (v0.1.x)
   knativeService:
     image:
       repository: ghcr.io/org/my-app
       tag: v1.0.0

   # After (v0.2.0)
   services:
     app:
       image:
         repository: ghcr.io/org/my-app
         tag: v1.0.0
   ```

2. Move `flagger:` inside the service entry:
   ```yaml
   # Before
   flagger:
     enabled: true

   # After
   services:
     app:
       flagger:
         enabled: true
   ```

3. Convert `kafka:` to `kafka.sources:` map with explicit `sink`:
   ```yaml
   # Before
   kafka:
     enabled: true
     source:
       topic: my-events

   # After
   kafka:
     sources:
       events:
         topic: my-events
         sink: app    # must match a key in services
   ```

## Examples

The [examples/](../../../examples/) directory contains reference implementations:

*   **minimal** — Single Knative service with env vars and resource limits.
*   **full-stack** — Multi-service deployment with PostgreSQL, Kafka, DragonflyDB, and Flagger.
*   **postgres-only** — API service with CloudNativePG integration.
*   **kafka-consumer** — Consumer service with KafkaSource and DLQ.
*   **kafka-broker** — Kafka Broker with filtered Triggers and a broker-sink KafkaSource.
*   **kafka-source-net** — KafkaSource with TLS and SASL against an external Kafka cluster.
*   **kafka-strimzi** — Managed Strimzi cluster with TLS, SCRAM, topics, users, and a shared project topic.
*   **kafka-redpanda** — Managed Redpanda cluster with managed topics and a shared project topic.
*   **kafka-schema-registry** — External schema registry connection ConfigMap with placeholder auth and TLS Secret references.
*   **kafka-publish-topics** — Managed Strimzi cluster with a service consuming `incoming-events` and publishing to a distinct `outgoing-events` topic.
*   **kafka-service-binding** — Managed Strimzi cluster with Knative and Deployment services using the Kafka connection binding and topic env vars.
*   **generated-managed-kafka** — Values snapshot from a generated managed-Redpanda project with a Broker, Triggers, DLQ sources, and Ceph RGW bucket notifications.
*   **dragonfly-cache** — Knative service with DragonflyDB caching, auth, TLS, and snapshots.
*   **longrunning-websocket** — Websocket gateway as a standard Deployment workload with a ClientIP core Service, a PodDisruptionBudget, and a preStop drain delay.
*   **object-bucket-notifications** — App-accessible Ceph RGW bucket with `envFrom` and named-env bindings, plus managed Kafka bucket notifications.
*   **object-bucket-notifications-auth-strimzi** — Managed Strimzi Kafka cluster with SCRAM and TLS for authenticated bucket notifications.
*   **object-bucket-notifications-auth-redpanda** — Managed Redpanda Kafka cluster with SCRAM and TLS for authenticated bucket notifications.
*   **lakehouse-gravitino** — Optional Gravitino server with an external JDBC metastore/Iceberg catalog and a Ceph RGW S3 warehouse (placeholder Secret names only).

## CI/CD

The repository uses GitHub Actions for automated quality assurance:

*   **Lint and Test**: Runs `helm lint`, validates `values.yaml` against a JSON schema, runs `helm upgrade --dry-run` with the chart defaults and a generated managed-Kafka project's values, renders templates for all examples, and executes unit tests. It also runs a PR-level Kyverno policy gate that renders the opt-in admission policies and checks the `test/kyverno/` fixtures with the Kyverno CLI, and a docs check that fails when this README is out of sync with `values.yaml`.
*   **Release**: Triggers when a chart's `Chart.yaml` version changes on `main` (diff-detected on each push), packaging and pushing that chart to GHCR as an OCI artifact and tagging it `<chart>-v<version>` (for example `ksvc-v1.0.0`). Pushing a matching `<chart>-v<version>` tag also triggers a release.
*   **Integration Test**: Nightly Kind cluster deployment that verifies CRD compatibility and server-side dry-runs for all example configurations. A `kyverno-guardrails-e2e` job installs Kyverno, applies the fixtures in `test/kyverno/`, and asserts the guardrail policies deny invalid scaling/replica specs while admitting compliant ones.

## Testing

Unit tests use the `helm-unittest` plugin and live in the `test-chart` wrapper.

```bash
cd charts/library/ksvc
helm dependency build test-chart
helm unittest test-chart
```

## Development

1.  Add new templates to `charts/library/ksvc/templates/classes/`.
2.  Register the new class in `charts/library/ksvc/templates/loader/_generate.tpl`.
3.  Add corresponding unit tests in `charts/library/ksvc/test-chart/tests/`.
4.  Update example configurations in `examples/` to reflect new capabilities.
5.  Run `make lint`, `make test`, and `make docs` before submitting changes.

----------------------------------------------
Autogenerated from chart metadata using [helm-docs v1.14.2](https://github.com/norwoodj/helm-docs/releases/v1.14.2)
