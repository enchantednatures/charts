# Changelog

All notable changes to the `ksvc` and `ksvc-app` charts are recorded here. The
format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the
project follows [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

This file tracks the product lines behind the charts. Exact chart patch and
prerelease versions (for example `ksvc` `1.0.0-rc.1.4` and `ksvc-app` `0.7.5`)
are documented by the generated GitHub Release notes attached to each published
OCI artifact, so a patch or prerelease does not need its own entry here. The
`1.0.0` section below covers every chart that targets the `1.0.0` values API.

## [2.8.0] - 2026-12-28

### Added

- `services.<key>.kafka` binds a Knative Service or Deployment to a Kafka
  connection. The chart derives metadata from `kafka.cluster` (Strimzi or
  Redpanda, listeners, TLS, and SCRAM) when a managed cluster is enabled,
  otherwise from `kafka.bootstrapServers`, with explicit binding overrides
  validated against those sources. A non-secret `<release>-kafka-connection`
  ConfigMap is rendered only when a service opts in; credentials use
  `secretKeyRef`, TLS CA and client certificates mount from Secrets at
  `/etc/ssl/kafka`, and managed SCRAM mode renders the username Secret.
- Binding `mode: env` maps connection fields and publish/source topic names
  through configurable `envNames` (empty targets are skipped); `envNames.topics`
  and `envNames.sources` expose resolved topic names for `kafka.topics` entries
  and `kafka.sources` entries that sink to the service. Existing
  `services.<key>.env` entries win on target-name conflicts and generated
  variables are placed before user env for `$(VAR)` expansion. `mode: envFrom`
  adds the ConfigMap and credential Secret refs. Both workload types support
  the binding.
- Render-time validation rejects contradictory bootstrap, TLS, SASL, and
  security-protocol overrides, invalid external Secret/ConfigMap/env names,
  dangling topic/source references, duplicate targets, unknown fields, and
  malformed shapes. Unit tests cover Strimzi, Redpanda, external plaintext,
  TLS/SASL/mTLS combinations, env overrides, skips, conflicts, both workload
  types, and validation; `examples/kafka-service-binding` demonstrates the
  binding.

## [2.7.0] - 2026-12-26

### Added

- Bucket notifications can authenticate to the chart-managed Strimzi or
  Redpanda cluster with SCRAM. The chart derives the managed Kafka username and
  password Secrets, renders `CephBucketTopic.spec.endpoint.kafka.mechanism`,
  `userSecretRef`, and `passwordSecretRef`, and grants the managed Kafka user
  `Write`/`Describe` ACLs on every notification topic.
- Bucket notifications support TLS to the managed Kafka cluster, including
  `useSSL`, `disableVerifySSL`, the provider TLS listener, and the managed CA
  for notification KafkaSources. The authenticated/TLS path is Experimental.
- Per-notification `mechanism`, `userSecretRef`, `passwordSecretRef`, `useSSL`,
  and `disableVerifySSL` overrides, with bucket-level defaults.
- Bucket notifications can be used with `kafka.cluster.topics.create: false`
  when the topics and ACLs are pre-created or provider auto-create is allowed.
- cert-manager-backed TLS for managed Kafka clusters, with a generated CA
  chain, plus per-event notification queues with independent partitions,
  prefix/suffix filters, topic-name templates, and sink services.
- `kafka.sources.<key>.partitions` overrides the default
  `kafka.cluster.topics.partitions` for chart-created managed topics; shared
  topics preserve an explicit partition count and reject conflicting explicit
  values. Strimzi client-auth mTLS configures `spec.clientsCa` from the same
  cert-manager CA as `spec.clusterCa`.

### Breaking changes

- **Chart**: `ksvc` `2.6.0` to `2.7.0`
- **Affected values**: `objectBuckets.<key>.notifications`
- **Before**: Legacy notifications rendered `CephBucketNotification` and
  `CephBucketTopic` resources without per-event `KafkaSource` resources, so no
  `sink` was required.
- **After**: The chart renders one Knative Eventing `KafkaSource` per enabled
  event and requires `sink` on `notifications` or on each enabled event, plus
  the Knative Eventing `KafkaSource` CRD and controller.
- **Migration**: Add `sink` (or a per-event `sink`) for every enabled
  notification, install the Knative Eventing `KafkaSource` CRD and controller,
  and remove any manually configured notification `KafkaSource`s and/or broker
  `Trigger`s for the same notification topics to avoid duplicate event
  delivery.

### Changed

- Authenticated bucket notifications require Rook >= 1.18 for
  `CephBucketTopic` Kafka Secret references. `disableVerifySSL` defaults to
  `true` when TLS is enabled because Rook has no CA reference for Kafka topics;
  set it to `false` only when the RGW pods trust the Kafka CA.
- Long derived bucket-notification resource names (synthetic `KafkaSource`,
  DLQ, and SASL type Secret names, notification resources and Secrets) and
  default notification topic names, plus cert-manager Kafka TLS resource names,
  are now hash-truncated to stay within Kubernetes' 63-character limit and
  avoid collisions. Short names are unchanged. Stable user `kafka.sources`
  `KafkaSource`/DLQ/SASL type Secret names keep their previous truncation
  behavior, and `KafkaSource` consumer group IDs remain untruncated so existing
  sources keep their offsets.

## [2.6.0] - 2026-12-26

### Added

- `kafka.sources.<key>.annotations` sets metadata annotations on each rendered
  `KafkaSource`, merged over `global.annotations` with per-source keys taking
  precedence. This enables Knative Eventing KEDA autoscaling annotations
  (`autoscaling.eventing.knative.dev/min-scale` / `max-scale`) and other
  per-source metadata without a post-renderer.

## [2.5.0] - 2026-12-26

### Added

- **Experimental:** opt-in external/existing schema registry support through
  `kafka.schemaRegistry`. When enabled, the chart renders one deterministic
  `<release>-schema-registry-connection` `ConfigMap` containing `endpoint`,
  `compatibility`, and optional auth/TLS Secret reference metadata; it never
  accepts or renders inline credentials. Render-time validation covers the
  http(s) endpoint URL (including optional port 1-65535), the
  Confluent-compatible compatibility enum, Kubernetes Secret names/key
  references plus client cert/key pairing, nested map shapes, and unknown-key
  rejection (including inline auth credentials). External
  registry use does not require `kafka.cluster.enabled`. Managed registry
  deployments and automatic service-level binding remain documented
  follow-ups.
- `examples/kafka-schema-registry/` showing an external registry connection
  with placeholder auth and TLS Secret names.

## [2.4.0] - 2026-12-26

### Added

- **Experimental:** optional `lakehouse.gravitino` component that deploys Apache
  Gravitino `2.0.0` with an embedded Iceberg REST catalog. Disabled by default;
  enabled renders a Deployment, Service, server configuration ConfigMap
  (`<release>-gravitino-config`), connection ConfigMap
  (`<release>-gravitino-connection` with `uri`, `catalog`, and `warehouse`),
  and an optional PodDisruptionBudget, all using chart labels/annotations,
  hardened security defaults, upstream health probes, and deterministic names.
- `lakehouse.gravitino` values, schema coverage, render-time validators, unit
  tests, and the `examples/lakehouse-gravitino` reference example. The S3
  warehouse reuses an existing `objectBuckets.<key>` entry via `bucketRef`,
  deriving bucket name, endpoint URL, region, warehouse URI, and claim-named
  `AWS_ACCESS_KEY_ID`/`AWS_SECRET_ACCESS_KEY` references, with optional
  `path`, `endpointURL`, `region`, and `pathStyleAccess` overrides.
- Render-time validation for Gravitino image/tag/pins, replicas, ports,
  resources, probes, service settings, PDB exclusivity/bounds, external
  metastore and Iceberg JDBC URLs with Secret references, and the referenced
  warehouse bucket.

### Notes

- The first cut keeps Gravitino's metastore and Iceberg JDBC catalog external;
  it does not provision CNPG databases/roles and does not implement service
  binding (issue #168). `iceberg.auth` is reserved but rejected with a clear
  validation error because pinned Gravitino `2.0.0` has no clean
  Secret-backed Iceberg REST client-auth configuration.
- Credentials are never rendered into ConfigMaps or examples; they are wired
  through `secretKeyRef` environment variables and the claim Secret.

## [2.3.0] - 2026-12-26

### Added

- `kafka.topics` declares chart-managed publish topics for managed Strimzi and
  Redpanda clusters. Each entry accepts optional `topic` (defaults to the map
  key), `partitions` (defaults to `kafka.cluster.topics.partitions`), and
  `replicationFactor` (defaults to and clamps against the existing
  `ksvc.kafkaTopicReplicationFactor` rules). With
  `kafka.cluster.topics.create: true`, the chart renders one
  `KafkaTopic`/`Topic` per distinct source, enabled bucket-notification, and
  publish topic. With `kafka.cluster.topics.create: false`, no topic CRs render
  and the publish topics must already exist.
- Managed SCRAM users receive deduplicated `Write` and `Describe` ACLs for
  `kafka.topics` publish topics. Source topics keep their existing ACLs, and a
  topic that is both a source and a publish target emits one ACL entry with the
  union of operations. Consumer-group ACLs are unchanged.
- Validation rejects invalid `kafka.topics` map keys, raw topic names longer
  than 249 characters, provider-specific topic names (including Strimzi names
  with characters outside Kafka's allowed set or reserved `.`/`..` names),
  non-integer or out-of-range partition/replication values, Strimzi
  replication factors below the cluster's effective `min.insync.replicas`
  (including an explicit `kafka.cluster.strimzi.extraSpec.kafka.config["min.insync.replicas"]`
  override), duplicate publish topic declarations, and metadata-name collisions
  with derived source or bucket-notification topics. Provider auto-create
  overrides remain rejected while `kafka.cluster.topics.create: true`.
- Added the `examples/kafka-publish-topics` example showing a service consuming
  `incoming-events` and publishing to a distinct `outgoing-events` topic.

## [2.2.0] - 2026-12-26

### Added

- `services.<key>.workload.strategy.type` selects the Deployment rollout
  strategy: `RollingUpdate` (default, preserving the existing rendered output)
  or `Recreate`, which renders `strategy: { type: Recreate }` without a
  `rollingUpdate` block. Combining `Recreate` with non-default `maxUnavailable`
  or `maxSurge` values fails rendering with an actionable error instead of
  silently ignoring them. `Recreate` is Deployment-only; setting it on a
  Knative workload fails rendering. Render-time validation also rejects
  non-map `workload`/`workload.strategy` blocks and non-string `strategy.type`
  with actionable errors when consumer wrappers bypass `values.schema.json`.
- Documented single-replica PodDisruptionBudget semantics: a PDB cannot provide
  availability for one replica and can block node drains. `podDisruptionBudget.enabled`
  remains the explicit opt-in/opt-out, and existing single-replica PDB
  configurations remain accepted.

## [2.1.0] - 2026-12-23

### Added

- `services.<key>.serviceAccountName` references an existing Kubernetes
  ServiceAccount for the service's pods. It is rendered as
  `spec.template.spec.serviceAccountName` on both Knative Services and
  Deployment workloads when non-empty; the default (`""`) uses the namespace's
  default ServiceAccount and leaves rendered output unchanged. The chart does
  not create ServiceAccounts or RBAC.

## [2.0.0] - 2026-11-22

### Added

- A live Redpanda managed-Kafka cold-start e2e job. The Strimzi e2e now records
  cluster and topic/user readiness timings in the workflow step summary.
- Documented the managed Kafka Helm wait surface, including the resources Flux
  health-checks through kstatus and the `10m` install/upgrade timeout requirement
  for cold clusters.

### Changed

- **Breaking:** managed Kafka now fails rendering when provider auto-create is
  enabled while `kafka.cluster.topics.create` is true. The chart owns managed
  topic lifecycle, and auto-created topics bypass the chart's partition and
  replication settings while adding a redundant readiness gate. Consumers that
  set Redpanda `config.cluster.auto_create_topics_enabled` or Strimzi
  `auto.create.topics.enable` must remove the override, or set
  `kafka.cluster.topics.create: false` and manage topics outside the chart.

## [1.3.1] - 2026-11-22

### Fixed

- CI now validates the chart's default `values.yaml` against
  `values.schema.json` and runs `helm upgrade --dry-run` for both the chart
  defaults and values from a generated managed-Kafka project. This prevents the
  values/schema drift that broke manual upgrades in issue #149.

## [1.3.0] - 2026-11-06

### Added

- `pingsources` entries now sink to the chart's Kafka Broker when
  `kafka.broker.enabled: true`, matching `kafka.sources`. The PingSource omits
  `sink` in that mode and Triggers fan out the scheduled CloudEvents.

### Changed

- Setting `pingsources.<key>.sink` while `kafka.broker.enabled: true` now fails
  rendering instead of bypassing the Broker. Remove `sink` to route scheduled
  events through Kafka, or disable the Broker to keep a direct service sink.

## [1.2.1] - 2026-11-04

### Fixed

- Label `ObjectBucketClaim`s with `bucket-notification-<notification-name>` so
  Rook applies the referenced `CephBucketNotification`. The previous
  `bucket-notification-<event>` key did not match Rook's label contract and
  notifications were silently ignored.
- Truncate long derived notification names and append a short hash so the
  `bucket-notification-<name>` label key stays within Kubernetes' 63-character
  limit.

## [1.2.0] - 2026-11-03

### Added

- `global.clusterDomain` (default `cluster.local`) controls generated managed
  Kafka bootstrap addresses, Flagger k6 service URLs, and certificate SANs.
- `flagger.loadTester.*` defines the load-tester namespace/service/scheme/port/
  path; `services.<key>.flagger.loadTest.webhookUrl` now defaults to an empty
  string and derives its value from it. New `smokePath`, `path`, `smokeTimeout`,
  and `timeout` fields cover the generated k6 webhooks.
- `kafka.bootstrapServers` sets the default bootstrap list for KafkaSources and
  the Broker. `kafka.cluster.listeners.plainPort`/`tlsPort` configure managed
  Kafka listener ports.
- `postgres.monitoring.podMonitor.*` and `postgres.monitoring.prometheusRule.*`
  expose discovery labels, scrape interval/timeout, path, scheme, and rule
  evaluation interval.
- Kafka source and trigger DLQs accept `dlq.port` and `dlq.env`.
- `services.<key>.objectBuckets` binds an `objectBuckets` entry to an app via
  `envFrom` or individual named environment variables. The claim Secret and
  ConfigMap names can be overridden.
- **Experimental:** `objectBuckets.<key>.notifications` publishes Ceph RGW
  bucket events to the chart-managed Kafka cluster. Events are opt-in per key
  (`put`, `post`, `copy`, `multipart`, `delete`, `delete-marker`) and create a
  `CephBucketTopic`, `CephBucketNotification`, and Kafka topic. The current
  release supports the plaintext, unauthenticated managed listener only;
  authenticated/TLS notifications are tracked in issue #137.

### Changed

- The default `prometheus.io/port` annotation follows
  `services.<key>.port` unless the annotation is set explicitly.

## [1.0.0] - 2026-11-02

The first stable release of the multi-service library. Consumers moving from
`0.5.0` should follow the [migration guide](MIGRATION.md), which documents every
breaking change with before/after values.

### Added

- The `services` map renders one Knative Service per key, or an `apps/v1`
  Deployment plus `Service` and optional PodDisruptionBudget when
  `services.<key>.workload.type: Deployment`. Each service can enable its own
  Flagger canary, autoscaling, annotations, and resource settings.
- Managed Kafka clusters on Strimzi or Redpanda, Knative Broker and Trigger
  eventing, KafkaSource delivery with retries and a dead-letter handler, and
  PingSource scheduled events.
- CloudNativePG PostgreSQL clusters with poolers, scheduled backups, Prometheus
  monitoring, and Ceph RGW `ObjectBucketClaim` wiring for backups and Dragonfly
  snapshots.
- DragonflyDB cache clusters with optional persistence, Kyverno admission
  guardrails, and Kyverno scaling policies.
- `ksvc-app`, a thin application chart that exposes the `ksvc` values surface
  through a normal Helm dependency.
- A JSON schema for `values.yaml`, schema positive/negative tests, and CI
  coverage across Helm 3.17 and 4.x and Kubernetes 1.28, 1.30, and 1.32.
- Signed OCI releases with cosign keyless signatures, Syft SBOMs, and SLSA
  provenance, plus a documented verification procedure in
  [RELEASING.md](RELEASING.md).

### Changed

- The values API is frozen for the 1.0 line. `ksvc-app` exposes the same values
  as the library, and `stability` is no longer an experimental surface.
- Release automation now gates on required checks, reconciles the OCI artifact,
  git tag, and GitHub Release independently, and repairs missing metadata
  without republishing an existing version.
- Default PostgreSQL statement logging was removed in 0.7.3; `postInitSQL` now
  only enables `pg_stat_statements` by default.
- `global.nameOverride` now sets `app.kubernetes.io/name` on release-wide
  resources, while resource names still derive from `global.fullnameOverride`
  or the release name.
- `bucketRef` derives backup and snapshot destination paths, endpoints, and
  credentials unless the consumer sets an explicit value.

### Removed

- `services.<key>.flagger.metrics.prometheusAddress` was removed from the
  values schema and loader; Flagger's metrics provider is configured on the
  Flagger installation instead.
- `kafka.sources.<key>.topic` is no longer required and defaults to `events`.
- The pre-0.5.0 top-level `knativeService`, `flagger`, and `kafka` layouts are
  no longer supported.

### Fixed

- Deployment-mode services no longer share selectors with Knative Services, and
  immutable selector changes are documented as requiring resource recreation.
- `objectBuckets` keys are capped at 53 characters so the generated claim name
  never truncates at the Kubernetes 63-character limit.
- The chart no longer validates `maxUnavailable` against the replica count; the
  behavior is documented as intentional for percentage and integer inputs.

[1.2.0]: https://github.com/enchantednatures/charts/releases/tag/ksvc-v1.2.0
[1.0.0]: https://github.com/enchantednatures/charts/releases/tag/ksvc-v1.0.0
