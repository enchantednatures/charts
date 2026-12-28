{{/*
Expand the name of the chart.
Knative services MUST use hyphens, never underscores.
*/}}
{{- define "ksvc.name" -}}
{{- $override := "" }}
{{- if .Values.global }}
{{-   $override = .Values.global.nameOverride | default "" }}
{{- end }}
{{- default .Chart.Name $override | trunc 63 | trimSuffix "-" | replace "_" "-" }}
{{- end }}

{{/*
ksvc.globalName — Label value for release-wide resources.
When global.nameOverride is set it replaces the release fullname for the
app.kubernetes.io/name label only; resource names stay fullname-based.
*/}}
{{- define "ksvc.globalName" -}}
{{- $override := "" }}
{{- if .Values.global }}
{{-   $override = .Values.global.nameOverride | default "" }}
{{- end }}
{{- if $override }}
{{- $override | trunc 63 | trimSuffix "-" | replace "_" "-" }}
{{- else }}
{{- include "ksvc.fullname" . }}
{{- end }}
{{- end }}

{{/*
Create a default fully qualified app name.
*/}}
{{- define "ksvc.fullname" -}}
{{- if and .Values.global .Values.global.fullnameOverride }}
{{- .Values.global.fullnameOverride | trunc 63 | trimSuffix "-" | replace "_" "-" }}
{{- else }}
{{- .Release.Name | trunc 63 | trimSuffix "-" | replace "_" "-" }}
{{- end }}
{{- end }}

{{/*
Chart label value.
*/}}
{{- define "ksvc.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
ksvc.serviceName — Derive resource name for a service entry.
Expects context: dict with "root" (top-level context), "key" (service map key),
and "svc" (the service config dict).
When svc.nameOverride is set, it replaces the key as the name suffix.
An empty nameOverride produces just <fullname> (no suffix), which is useful
for single-service deployments that want a clean resource name.
Returns: <fullname>-<suffix>  (or just <fullname> when suffix is empty)
*/}}
{{- define "ksvc.serviceName" -}}
{{- $fullname := include "ksvc.fullname" .root -}}
{{- $suffix := .key -}}
{{- if and .svc (hasKey .svc "nameOverride") -}}
  {{- $suffix = .svc.nameOverride -}}
{{- end -}}
{{- printf "%s-%s" $fullname $suffix | trunc 63 | trimSuffix "-" | replace "_" "-" }}
{{- end }}

{{/*
ksvc.objectBucketName — Derive the ObjectBucketClaim (and generated Secret/ConfigMap)
name for an objectBuckets entry. Unlike ksvc.serviceName, nameOverride is not
applicable: the claim is always <fullname>-<key>.
Expects context: dict with "root" (top-level context) and "key" (bucket map key).
Returns: <fullname>-<key>  (truncated to 63 chars, trailing dash trimmed)
*/}}
{{- define "ksvc.objectBucketName" -}}
{{- printf "%s-%s" (include "ksvc.fullname" .root) .key | trunc 63 | trimSuffix "-" | replace "_" "-" }}
{{- end }}

{{/*
ksvc.objectBucketNotificationTopicName — Kafka topic and CephBucketTopic name
for one bucket notification. Defaults to <fullname>-<bucket-key>-<event-key>;
objectBuckets.<key>.notifications.events.<event>.topicName overrides it. A
topicNameTemplate supports {release}, {bucket}, {event}, and {namespace}.
Expects context: dict with "root", "bucketKey", and "eventKey".
*/}}
{{- define "ksvc.objectBucketNotificationTopicName" -}}
{{- $buckets := .root.Values.objectBuckets | default dict -}}
{{- $bucket := index $buckets .bucketKey | default dict -}}
{{- $notifications := $bucket.notifications | default dict -}}
{{- $events := $notifications.events | default dict -}}
{{- $notification := index $events .eventKey | default dict -}}
{{- $override := $notification.topicName | default "" -}}
{{- if not $override -}}
{{- /* Legacy payloads stored the event entry directly under notifications. */ -}}
{{- if not $notification -}}
{{- $notification = index $notifications .eventKey | default dict -}}
{{- $override = $notification.topicName | default "" -}}
{{- end -}}
{{- end -}}
{{- if $override -}}
{{- $override | lower | replace "_" "-" | trunc 63 | trimSuffix "-" -}}
{{- else -}}
{{- $template := $notification.topicNameTemplate | default "" -}}
{{- if not $template -}}
{{- $template = $notifications.topicNameTemplate | default "{release}-{bucket}-{event}" -}}
{{- end -}}
{{- $topic := $template -}}
{{- $topic = replace "{release}" (include "ksvc.fullname" .root) $topic -}}
{{- $topic = replace "{bucket}" .bucketKey $topic -}}
{{- $topic = replace "{event}" .eventKey $topic -}}
{{- $topic = replace "{namespace}" .root.Release.Namespace $topic -}}
{{- $topic = $topic | lower | replace "_" "-" -}}
{{- if gt (len $topic) 63 -}}
{{- include "ksvc.hashTruncateName" (dict "name" $topic "maxLength" 63) -}}
{{- else -}}
{{- $topic | trunc 63 | trimSuffix "-" -}}
{{- end -}}
{{- end -}}
{{- end }}

{{/*
ksvc.objectBucketNotificationName — CephBucketNotification name (also the
notification label value on the ObjectBucketClaim). It is always derived from
the release/bucket/event so it stays a valid label value even when topicName is
overridden.

Rook reads the label key bucket-notification-<name>, whose name part is limited
to 43 characters by Kubernetes' 63-character label-key limit. Longer names are
truncated and suffixed with a short hash so distinct notifications cannot
collide.
*/}}
{{- define "ksvc.objectBucketNotificationName" -}}
{{- $base := printf "%s-%s-%s" (include "ksvc.fullname" .root) .bucketKey .eventKey | replace "_" "-" -}}
{{- if gt (len $base) 43 -}}
{{- $hash := sha256sum $base | trunc 8 -}}
{{- printf "%s-%s" (trunc 34 $base | trimSuffix "-") $hash -}}
{{- else -}}
{{- $base -}}
{{- end -}}
{{- end }}

{{/*
ksvc.hashTruncateName — Truncate an overlong derived name to maxLength (63 by
default) by keeping a sanitized prefix and appending a deterministic 8-character
sha256 suffix. Callers only invoke this when the original name exceeds the
limit, so short-name outputs remain byte-identical to their legacy rendering.
Expects context: dict with "name" and optional "maxLength".
*/}}
{{- define "ksvc.hashTruncateName" -}}
{{- $name := .name -}}
{{- $max := int (.maxLength | default 63) -}}
{{- $hash := sha256sum $name | trunc 8 -}}
{{- $prefixLen := int (sub $max 9) -}}
{{- $prefix := trunc $prefixLen ($name | lower | replace "_" "-") | trimSuffix "-" -}}
{{- printf "%s-%s" $prefix $hash -}}
{{- end }}

{{/*
ksvc.hasObjectBucketNotifications — "true" when at least one enabled bucket
notification exists. Used to decide whether to render Kafka topic resources.
*/}}
{{- define "ksvc.hasObjectBucketNotifications" -}}
{{- $found := false -}}
{{- range $bucketKey, $bucket := .Values.objectBuckets -}}
{{- $notifications := $bucket.notifications | default dict -}}
{{- $events := $notifications.events | default dict -}}
{{- if not $events -}}
{{- $events = $notifications -}}
{{- end -}}
{{- range $eventKey, $notification := $events -}}
{{- if and (kindIs "map" $notification) ($notification.enabled) -}}{{- $found = true -}}{{- end -}}
{{- end -}}
{{- end -}}
{{- if $found -}}true{{- end -}}
{{- end }}

{{/*
ksvc.collectObjectBucketNotificationTopics — add every enabled notification
topic to the passed-in "topics" dict. Used by managed topic rendering and
Kafka user ACLs so notification topics share the same deduplication and
publish-topic operation union, including when kafka.cluster.topics.create=false.
Expects context: dict with "root" and "topics".
*/}}
{{- define "ksvc.collectObjectBucketNotificationTopics" -}}
{{- $root := .root -}}
{{- $topics := .topics -}}
{{- range $bucketKey, $bucket := $root.Values.objectBuckets -}}
{{- $notifications := $bucket.notifications | default dict -}}
{{- $events := $notifications.events | default dict -}}
{{- if not $events -}}
{{- $events = $notifications -}}
{{- end -}}
{{- range $eventKey, $notification := $events -}}
{{- if and (kindIs "map" $notification) ($notification.enabled) -}}
{{- $topicName := include "ksvc.objectBucketNotificationTopicName" (dict "root" $root "bucketKey" $bucketKey "eventKey" $eventKey) -}}
{{- $_ := set $topics $topicName true -}}
{{- end -}}
{{- end -}}
{{- end -}}
{{- end }}

{{/*
ksvc.objectBucketKafkaAuthSecretName — chart-rendered Secret holding the
managed Kafka username used by CephBucketTopic.spec.endpoint.kafka.userSecretRef.
The password always comes from the managed KafkaUser/User Secret.
*/}}
{{- define "ksvc.objectBucketKafkaAuthSecretName" -}}
{{- $base := printf "%s-object-bucket-kafka-auth" (include "ksvc.fullname" .) -}}
{{- if gt (len $base) 63 -}}
{{- include "ksvc.hashTruncateName" (dict "name" $base "maxLength" 63) -}}
{{- else -}}
{{- $base | trunc 63 | trimSuffix "-" | replace "_" "-" -}}
{{- end -}}
{{- end }}

{{- define "ksvc.postgresName" -}}
{{- printf "%s-postgres" (include "ksvc.fullname" .) }}
{{- end }}

{{- define "ksvc.dragonflyName" -}}
{{- printf "%s-dragonfly" (include "ksvc.fullname" .) }}
{{- end }}

{{/*
ksvc.dragonflyConnectionName — Non-secret Dragonfly connection metadata
ConfigMap rendered when a service binds to the chart-managed cache.
*/}}
{{- define "ksvc.dragonflyConnectionName" -}}
{{- $base := include "ksvc.fullname" . | replace "_" "-" | trunc 41 | trimSuffix "-" -}}
{{- printf "%s-dragonfly-connection" $base }}
{{- end }}

{{/*
ksvc.dragonflyHost — In-cluster DNS name of the Dragonfly Service created by
the Dragonfly operator, honoring dragonfly.serviceSpec.name when set.
*/}}
{{- define "ksvc.dragonflyHost" -}}
{{- $df := .Values.dragonfly | default dict -}}
{{- $serviceSpec := $df.serviceSpec | default dict -}}
{{- $name := $serviceSpec.name | default "" | toString -}}
{{- if not $name -}}
  {{- $name = include "ksvc.dragonflyName" . -}}
{{- end -}}
{{- $ns := .Release.Namespace | default "default" -}}
{{- $domain := include "ksvc.clusterDomain" . -}}
{{- printf "%s.%s.svc.%s" $name $ns $domain }}
{{- end }}

{{/*
ksvc.dragonflyTLSEnabled — "true" when Dragonfly serves TLS via either a
referenced certificate Secret or the chart-managed cert-manager Certificate.
*/}}
{{- define "ksvc.dragonflyTLSEnabled" -}}
{{- $df := .Values.dragonfly | default dict -}}
{{- $tls := $df.tls | default dict -}}
{{- $cm := $tls.certManager | default dict -}}
{{- if or $tls.secretName $cm.enabled -}}true{{- else -}}false{{- end -}}
{{- end }}

{{/*
ksvc.hasDragonflyBinding — "true" when any service opts into the Dragonfly
connection binding.
*/}}
{{- define "ksvc.hasDragonflyBinding" -}}
{{- $found := false -}}
{{- $services := .Values.services | default dict -}}
{{- if kindIs "map" $services -}}
  {{- range $key, $svc := $services -}}
    {{- if and (kindIs "map" $svc) (hasKey $svc "dragonfly") -}}
      {{- if kindIs "map" (index $svc "dragonfly") -}}{{- $found = true -}}{{- end -}}
    {{- end -}}
  {{- end -}}
{{- end -}}
{{- if $found -}}true{{- end -}}
{{- end }}

{{/*
Truncate the base fullname before appending each fixed Gravitino suffix so
long release names keep the suffix and stay distinct within the 63-char limit.
*/}}
{{- define "ksvc.gravitinoName" -}}
{{- $base := include "ksvc.fullname" . | replace "_" "-" | trunc 53 | trimSuffix "-" -}}
{{- printf "%s-gravitino" $base }}
{{- end }}

{{- define "ksvc.gravitinoConfigName" -}}
{{- $base := include "ksvc.fullname" . | replace "_" "-" | trunc 46 | trimSuffix "-" -}}
{{- printf "%s-gravitino-config" $base }}
{{- end }}

{{- define "ksvc.gravitinoConnectionName" -}}
{{- $base := include "ksvc.fullname" . | replace "_" "-" | trunc 42 | trimSuffix "-" -}}
{{- printf "%s-gravitino-connection" $base }}
{{- end }}

{{- define "ksvc.postgresBackupStoreName" -}}
{{- printf "%s-postgres-backup-store" (include "ksvc.fullname" .) }}
{{- end }}

{{- define "ksvc.postgresServerTLSSecret" -}}
{{- printf "%s-postgres-server-tls" (include "ksvc.fullname" .) }}
{{- end }}

{{- define "ksvc.postgresClientTLSSecret" -}}
{{- printf "%s-postgres-client-tls" (include "ksvc.fullname" .) }}
{{- end }}

{{- define "ksvc.dragonflyServerTLSSecret" -}}
{{- printf "%s-dragonfly-server-tls" (include "ksvc.fullname" .) }}
{{- end }}

{{/*
ksvc.kafkaSourceName / ksvc.kafkaDlqName / ksvc.kafkaSourceSaslTypeSecretName —
Stable user kafka.sources names keep the legacy truncate-to-63 behavior so 2.7.0
does not rename existing resources. Synthetic bucket-notification sources use
the dedicated hash-truncated helpers below instead.
*/}}
{{- define "ksvc.kafkaSourceName" -}}
{{- printf "%s-%s-kafka-source" (include "ksvc.fullname" .root) .key | trunc 63 | trimSuffix "-" }}
{{- end }}

{{- define "ksvc.notificationKafkaSourceName" -}}
{{- $base := printf "%s-%s-kafka-source" (include "ksvc.fullname" .root) .key -}}
{{- if gt (len $base) 63 -}}
{{- include "ksvc.hashTruncateName" (dict "name" $base "maxLength" 63) -}}
{{- else -}}
{{- $base | trunc 63 | trimSuffix "-" -}}
{{- end -}}
{{- end }}

{{- define "ksvc.pingSourceName" -}}
{{- printf "%s-%s-ping-source" (include "ksvc.fullname" .root) .key | trunc 63 | trimSuffix "-" | replace "_" "-" }}
{{- end }}

{{- define "ksvc.kafkaDlqName" -}}
{{- printf "%s-%s-dlq" (include "ksvc.fullname" .root) .key | trunc 63 | trimSuffix "-" }}
{{- end }}

{{- define "ksvc.notificationKafkaDlqName" -}}
{{- $base := printf "%s-%s-dlq" (include "ksvc.fullname" .root) .key -}}
{{- if gt (len $base) 63 -}}
{{- include "ksvc.hashTruncateName" (dict "name" $base "maxLength" 63) -}}
{{- else -}}
{{- $base | trunc 63 | trimSuffix "-" -}}
{{- end -}}
{{- end }}

{{- define "ksvc.kafkaConsumerGroup" -}}
{{- printf "%s-%s-consumers" (include "ksvc.fullname" .root) .key -}}
{{- end }}

{{- define "ksvc.kafkaBrokerName" -}}
{{- printf "%s-kafka-broker" (include "ksvc.fullname" .) | trunc 63 | trimSuffix "-" | replace "_" "-" }}
{{- end }}

{{- define "ksvc.kafkaBrokerConfigName" -}}
{{- printf "%s-kafka-broker-config" (include "ksvc.fullname" .) | trunc 63 | trimSuffix "-" | replace "_" "-" }}
{{- end }}

{{- define "ksvc.kafkaSchemaRegistryConfigName" -}}
{{- printf "%s-schema-registry-connection" (include "ksvc.fullname" .) | trunc 63 | trimSuffix "-" | replace "_" "-" }}
{{- end }}

{{- define "ksvc.kafkaTriggerName" -}}
{{- printf "%s-%s-trigger" (include "ksvc.fullname" .root) .key | trunc 63 | trimSuffix "-" | replace "_" "-" }}
{{- end }}

{{- define "ksvc.kafkaTriggerDlqName" -}}
{{- printf "%s-%s-trigger-dlq" (include "ksvc.fullname" .root) .key | trunc 63 | trimSuffix "-" | replace "_" "-" }}
{{- end }}

{{- define "ksvc.kafkaSourceSaslTypeSecretName" -}}
{{- printf "%s-%s-kafka-sasl-type" (include "ksvc.fullname" .root) .key | trunc 63 | trimSuffix "-" | replace "_" "-" }}
{{- end }}

{{- define "ksvc.notificationKafkaSourceSaslTypeSecretName" -}}
{{- $base := printf "%s-%s-kafka-sasl-type" (include "ksvc.fullname" .root) .key -}}
{{- if gt (len $base) 63 -}}
{{- include "ksvc.hashTruncateName" (dict "name" $base "maxLength" 63) -}}
{{- else -}}
{{- $base | trunc 63 | trimSuffix "-" | replace "_" "-" -}}
{{- end -}}
{{- end }}

{{- define "ksvc.kafkaClusterName" -}}
{{- $cluster := .Values.kafka.cluster | default dict -}}
{{- $name := $cluster.name | default "" -}}
{{- if $name -}}
{{- $name | trunc 47 | trimSuffix "-" | replace "_" "-" -}}
{{- else -}}
{{- printf "%s-kafka" (include "ksvc.fullname" .) | trunc 47 | trimSuffix "-" | replace "_" "-" -}}
{{- end -}}
{{- end }}

{{/*
ksvc.kafkaTLSIssuerName / ksvc.kafkaCASecretName / ksvc.kafkaCAIssuerName —
cert-manager resources backing the chart-managed Kafka TLS chain.
*/}}
{{- define "ksvc.kafkaTLSIssuerName" -}}
{{- $base := printf "%s-kafka-selfsigned" (include "ksvc.fullname" .) -}}
{{- if gt (len $base) 63 -}}
{{- include "ksvc.hashTruncateName" (dict "name" $base "maxLength" 63) -}}
{{- else -}}
{{- $base | trunc 63 | trimSuffix "-" | replace "_" "-" -}}
{{- end -}}
{{- end }}

{{- define "ksvc.kafkaCASecretName" -}}
{{- $cluster := .Values.kafka.cluster | default dict -}}
{{- $tls := $cluster.tls | default dict -}}
{{- $cm := $tls.certManager | default dict -}}
{{- $override := $cm.caSecretName | default "" -}}
{{- if $override -}}
{{- $override -}}
{{- else -}}
{{- $base := printf "%s-kafka-ca" (include "ksvc.fullname" .) -}}
{{- if gt (len $base) 63 -}}
{{- include "ksvc.hashTruncateName" (dict "name" $base "maxLength" 63) -}}
{{- else -}}
{{- $base | trunc 63 | trimSuffix "-" | replace "_" "-" -}}
{{- end -}}
{{- end -}}
{{- end }}

{{- define "ksvc.kafkaCAIssuerName" -}}
{{- $cluster := .Values.kafka.cluster | default dict -}}
{{- $tls := $cluster.tls | default dict -}}
{{- $cm := $tls.certManager | default dict -}}
{{- $override := $cm.caIssuerName | default "" -}}
{{- if $override -}}
{{- $override -}}
{{- else -}}
{{- $base := printf "%s-kafka-ca-issuer" (include "ksvc.fullname" .) -}}
{{- if gt (len $base) 63 -}}
{{- include "ksvc.hashTruncateName" (dict "name" $base "maxLength" 63) -}}
{{- else -}}
{{- $base | trunc 63 | trimSuffix "-" | replace "_" "-" -}}
{{- end -}}
{{- end -}}
{{- end }}

{{- define "ksvc.kafkaClientTLSSecretName" -}}
{{- $base := printf "%s-kafka-client-tls" (include "ksvc.fullname" .) -}}
{{- if gt (len $base) 63 -}}
{{- include "ksvc.hashTruncateName" (dict "name" $base "maxLength" 63) -}}
{{- else -}}
{{- $base | trunc 63 | trimSuffix "-" | replace "_" "-" -}}
{{- end -}}
{{- end }}

{{/*
ksvc.kafkaClientCASecretName — Secret holding the client trust anchor.
cert-manager mode uses the chart CA Secret; native mode uses the provider's
generated CA Secret.
*/}}
{{- define "ksvc.kafkaClientCASecretName" -}}
{{- $cluster := .Values.kafka.cluster | default dict -}}
{{- $tls := $cluster.tls | default dict -}}
{{- $cm := $tls.certManager | default dict -}}
{{- if $cm.enabled -}}
{{- include "ksvc.kafkaCASecretName" . -}}
{{- else if eq ($cluster.provider | default "strimzi") "redpanda" -}}
{{- printf "%s-default-cert" (include "ksvc.kafkaClusterName" .) -}}
{{- else -}}
{{- printf "%s-cluster-ca-cert" (include "ksvc.kafkaClusterName" .) -}}
{{- end -}}
{{- end }}

{{- define "ksvc.kafkaUserName" -}}
{{- $cluster := .Values.kafka.cluster | default dict -}}
{{- $auth := $cluster.auth | default dict -}}
{{- $name := $auth.username | default "" -}}
{{- if $name -}}
{{- $name | trunc 63 | trimSuffix "-" | replace "_" "-" -}}
{{- else -}}
{{- printf "%s-kafka-user" (include "ksvc.fullname" .) | trunc 63 | trimSuffix "-" | replace "_" "-" -}}
{{- end -}}
{{- end }}

{{- define "ksvc.kafkaUserSecretName" -}}
{{- $cluster := .Values.kafka.cluster | default dict -}}
{{- if eq ($cluster.provider | default "strimzi") "redpanda" -}}
{{- printf "%s-kafka-user" (include "ksvc.fullname" .) | trunc 63 | trimSuffix "-" | replace "_" "-" -}}
{{- else -}}
{{- include "ksvc.kafkaUserName" . -}}
{{- end -}}
{{- end }}

{{- define "ksvc.kafkaTopicName" -}}
{{- . | lower | replace "_" "-" | trunc 63 | trimSuffix "-" -}}
{{- end }}

{{- define "ksvc.clusterDomain" -}}
{{- $global := .Values.global | default dict -}}
{{- $domain := $global.clusterDomain | default "cluster.local" | toString -}}
{{- $domain | trimSuffix "." -}}
{{- end }}

{{- define "ksvc.kafkaBootstrapServers" -}}
{{- $cluster := .Values.kafka.cluster | default dict -}}
{{- $name := include "ksvc.kafkaClusterName" . -}}
{{- $ns := .Release.Namespace | default "default" -}}
{{- $domain := include "ksvc.clusterDomain" . -}}
{{- $listeners := $cluster.listeners | default dict -}}
{{- $plainPort := int ($listeners.plainPort | default 9092) -}}
{{- $tlsPort := int ($listeners.tlsPort | default 9093) -}}
{{- if eq ($cluster.provider | default "strimzi") "redpanda" -}}
{{- printf "%s.%s.svc.%s:%d" $name $ns $domain $tlsPort -}}
{{- else -}}
{{- if and $cluster.tls $cluster.tls.enabled -}}
{{- printf "%s-kafka-bootstrap.%s.svc.%s:%d" $name $ns $domain $tlsPort -}}
{{- else -}}
{{- printf "%s-kafka-bootstrap.%s.svc.%s:%d" $name $ns $domain $plainPort -}}
{{- end -}}
{{- end -}}
{{- end }}

{{/*
ksvc.kafkaNotificationBootstrapServers — Bootstrap endpoint for a bucket
notification producer. Unlike KafkaSource clients, a notification event may
opt into the plaintext listener on a Strimzi cluster that also has TLS enabled.
Expects context: dict with "root" and boolean "useSSL".
*/}}
{{- define "ksvc.kafkaNotificationBootstrapServers" -}}
{{- $cluster := .root.Values.kafka.cluster | default dict -}}
{{- $name := include "ksvc.kafkaClusterName" .root -}}
{{- $ns := .root.Release.Namespace | default "default" -}}
{{- $domain := include "ksvc.clusterDomain" .root -}}
{{- $listeners := $cluster.listeners | default dict -}}
{{- $plainPort := int ($listeners.plainPort | default 9092) -}}
{{- $tlsPort := int ($listeners.tlsPort | default 9093) -}}
{{- if eq ($cluster.provider | default "strimzi") "redpanda" -}}
{{- printf "%s.%s.svc.%s:%d" $name $ns $domain $tlsPort -}}
{{- else -}}
{{- if .useSSL -}}
{{- printf "%s-kafka-bootstrap.%s.svc.%s:%d" $name $ns $domain $tlsPort -}}
{{- else -}}
{{- printf "%s-kafka-bootstrap.%s.svc.%s:%d" $name $ns $domain $plainPort -}}
{{- end -}}
{{- end -}}
{{- end }}

{{- define "ksvc.kafkaTopicReplicationFactor" -}}
{{- $cluster := .Values.kafka.cluster | default dict -}}
{{- $replicas := int ($cluster.replicas | default 3) -}}
{{- if eq ($cluster.provider | default "strimzi") "redpanda" -}}
{{- if lt $replicas 3 -}}1{{- else -}}3{{- end -}}
{{- else -}}
{{- if lt $replicas 3 -}}{{- $replicas -}}{{- else -}}3{{- end -}}
{{- end -}}
{{- end }}

{{/*
ksvc.kafkaTopicReplicationFactorFor — Resolve a per-topic replicationFactor
override, defaulting to and clamping against ksvc.kafkaTopicReplicationFactor.
Expects context: dict with "root" and optional "replicationFactor".
*/}}
{{- define "ksvc.kafkaTopicReplicationFactorFor" -}}
{{- $max := int (include "ksvc.kafkaTopicReplicationFactor" .root) -}}
{{- $rf := $max -}}
{{- if and (hasKey . "replicationFactor") (not (kindIs "invalid" .replicationFactor)) -}}
{{- $rf = int .replicationFactor -}}
{{- end -}}
{{- if gt $rf $max -}}{{- $rf = $max -}}{{- end -}}
{{- $rf -}}
{{- end }}

{{- define "ksvc.kafkaMinInSyncReplicas" -}}
{{- $rf := int (include "ksvc.kafkaTopicReplicationFactor" .) -}}
{{- if gt $rf 1 -}}{{- sub $rf 1 -}}{{- else -}}1{{- end -}}
{{- end }}

{{/*
ksvc.kafkaEffectiveMinInSyncReplicas — Effective Strimzi min.insync.replicas used
for the publish-topic replicationFactor floor. An explicit positive integer in
kafka.cluster.strimzi.extraSpec.kafka.config["min.insync.replicas"] wins because
extraSpec is merged last into the Kafka spec; absent or invalid overrides fall
back to ksvc.kafkaMinInSyncReplicas.
*/}}
{{- define "ksvc.kafkaEffectiveMinInSyncReplicas" -}}
{{- $effective := int (include "ksvc.kafkaMinInSyncReplicas" .) -}}
{{- $cluster := .Values.kafka.cluster | default dict -}}
{{- $strimzi := $cluster.strimzi | default dict -}}
{{- if kindIs "map" $strimzi -}}
  {{- $extraSpec := $strimzi.extraSpec | default dict -}}
  {{- if kindIs "map" $extraSpec -}}
    {{- $extraKafka := $extraSpec.kafka | default dict -}}
    {{- if kindIs "map" $extraKafka -}}
      {{- $config := $extraKafka.config | default dict -}}
      {{- if and (kindIs "map" $config) (hasKey $config "min.insync.replicas") -}}
        {{- $raw := index $config "min.insync.replicas" -}}
        {{- $rawText := "" -}}
        {{- if kindIs "string" $raw -}}
          {{- $rawText = trim $raw -}}
        {{- else if kindIs "float64" $raw -}}
          {{- if eq $raw (floor $raw) -}}
            {{- $rawText = printf "%.0f" $raw -}}
          {{- end -}}
        {{- else if or (kindIs "int" $raw) (kindIs "int64" $raw) -}}
          {{- $rawText = toString $raw -}}
        {{- end -}}
        {{- if and (regexMatch "^[0-9]+$" $rawText) (gt (int $rawText) 0) -}}
          {{- $effective = int $rawText -}}
        {{- end -}}
      {{- end -}}
    {{- end -}}
  {{- end -}}
{{- end -}}
{{- $effective -}}
{{- end }}
