{{/*
ksvc.class.kafkaRedpanda — Render the managed Redpanda cluster.

Context: root. Renders one cluster.redpanda.com/v1alpha2 Redpanda CR. The
chart-level `kafka.cluster.redpanda.extraClusterSpec` is merged into
`spec.clusterSpec` last (consumer values win) and is never emitted as a key.
*/}}
{{- define "ksvc.class.kafkaRedpanda" -}}
{{- $cluster := .Values.kafka.cluster -}}
{{- $name := include "ksvc.kafkaClusterName" . -}}
{{- $replicas := int $cluster.replicas -}}

{{/* CPU request -> Redpanda `resources.cpu.cores` (ceil of whole cores). */}}
{{- $cpuRaw := toString $cluster.resources.requests.cpu -}}
{{- $cores := 1 -}}
{{- if hasSuffix "m" $cpuRaw -}}
{{- $millis := int (trimSuffix "m" $cpuRaw) -}}
{{- $cores = div (add $millis 999) 1000 -}}
{{- else -}}
{{- $cores = int (ceil (float64 $cpuRaw)) -}}
{{- end -}}

{{- $persistentVolume := dict "enabled" true "size" (toString $cluster.storage.size) -}}
{{- if $cluster.storage.storageClassName -}}
{{- $_ := set $persistentVolume "storageClass" $cluster.storage.storageClassName -}}
{{- end -}}

{{- $listenersCfg := $cluster.listeners | default dict -}}
{{- $tlsPort := int ($listenersCfg.tlsPort | default 9093) -}}
{{- $listenerTLS := dict "enabled" $cluster.tls.enabled -}}
{{- $cm := $cluster.tls.certManager | default dict -}}
{{- if $cluster.tls.enabled -}}
{{- $_ := set $listenerTLS "cert" "default" -}}
{{- if $cm.clientAuth -}}
{{- $_ := set $listenerTLS "requireClientAuth" true -}}
{{- end -}}
{{- end -}}
{{- $kafkaListener := dict "port" $tlsPort "tls" $listenerTLS -}}
{{- if eq $cluster.auth.type "scram" -}}
{{- $_ := set $kafkaListener "authenticationMethod" "sasl" -}}
{{- end -}}

{{- $clusterSpec := dict -}}
{{- $_ := set $clusterSpec "statefulset" (dict "replicas" $replicas) -}}
{{- $_ := set $clusterSpec "storage" (dict "persistentVolume" $persistentVolume) -}}
{{- $_ := set $clusterSpec "resources" (dict
      "cpu" (dict "cores" $cores)
      "memory" (dict "container" (dict
        "min" (toString $cluster.resources.requests.memory)
        "max" (toString $cluster.resources.limits.memory)))) -}}
{{- $_ := set $clusterSpec "listeners" (dict "kafka" $kafkaListener) -}}
{{- $tlsSpec := dict "enabled" $cluster.tls.enabled -}}
{{- if and $cluster.tls.enabled $cm.enabled -}}
{{- $certSpec := dict
      "issuerRef" (dict "name" (include "ksvc.kafkaCAIssuerName" .) "kind" "Issuer")
      "applyInternalDNSNames" true
      "caEnabled" true
-}}
{{- $_ := set $tlsSpec "certs" (dict "default" $certSpec) -}}
{{- end -}}
{{- $_ := set $clusterSpec "tls" $tlsSpec -}}
{{- if eq $cluster.auth.type "scram" -}}
{{- $sasl := dict "enabled" true -}}
{{- if $cluster.redpanda.sasl.secretRef -}}
{{- $_ := set $sasl "secretRef" $cluster.redpanda.sasl.secretRef -}}
{{- end -}}
{{- $_ := set $clusterSpec "auth" (dict "sasl" $sasl) -}}
{{- end -}}
{{- if ge $replicas 3 -}}
{{- $_ := set $clusterSpec "config" (dict "cluster" (dict "default_topic_replications" (int (include "ksvc.kafkaTopicReplicationFactor" .)))) -}}
{{- end -}}
{{- $_ := set $clusterSpec "external" (dict "enabled" false) -}}

{{- $extraClusterSpec := $cluster.redpanda.extraClusterSpec | default dict -}}
{{- if $extraClusterSpec -}}
{{- $_ := mustMergeOverwrite $clusterSpec $extraClusterSpec -}}
{{- end -}}
apiVersion: cluster.redpanda.com/v1alpha2
kind: Redpanda
metadata:
  name: {{ $name }}
  namespace: {{ .Release.Namespace }}
  labels:
    {{- include "ksvc.labels" . | nindent 4 }}
spec:
  clusterSpec:
    {{- toYaml $clusterSpec | nindent 4 }}
{{- end }}

{{/*
ksvc.class.kafkaRedpandaTopic — Render one managed Kafka topic.

Context: dict "root" $ "topic" <raw topic name>. The topic is emitted verbatim
because validators require a DNS-1123 subdomain for Redpanda topics.
*/}}
{{- define "ksvc.class.kafkaRedpandaTopic" -}}
{{- $root := .root -}}
{{- $cluster := $root.Values.kafka.cluster -}}
{{- $partitions := $cluster.topics.partitions -}}
{{- if and (hasKey . "partitions") (not (kindIs "invalid" .partitions)) -}}
{{- $partitions = .partitions -}}
{{- end -}}
{{- $replicationFactor := include "ksvc.kafkaTopicReplicationFactor" $root -}}
{{- if and (hasKey . "replicationFactor") (not (kindIs "invalid" .replicationFactor)) -}}
{{- $replicationFactor = .replicationFactor -}}
{{- end -}}
apiVersion: cluster.redpanda.com/v1alpha2
kind: Topic
metadata:
  name: {{ .topic }}
  namespace: {{ $root.Release.Namespace }}
  labels:
    {{- include "ksvc.labels" $root | nindent 4 }}
spec:
  cluster:
    clusterRef:
      name: {{ include "ksvc.kafkaClusterName" $root }}
  partitions: {{ int $partitions }}
  replicationFactor: {{ int $replicationFactor }}
{{- end }}

{{/*
ksvc.class.kafkaRedpandaUser — Render the managed SCRAM user and its ACLs.

Context: root. The operator creates/adopts the password Secret, so the chart
never renders it. One topic ACL is emitted per distinct topic (deduplicating
source, bucket-notification, and publish topics) and one group ACL per distinct
effective consumer group.
*/}}
{{- define "ksvc.class.kafkaRedpandaUser" -}}
{{- $topics := dict -}}
{{- $groups := dict -}}
{{- $notificationTopics := dict -}}
{{- include "ksvc.collectObjectBucketNotificationTopics" (dict "root" . "topics" $notificationTopics) -}}
{{- range $key, $source := .Values.kafka.sources -}}
{{- $ops := index $topics $source.topic | default dict -}}
{{- $_ := set $ops "Read" true -}}
{{- $_ := set $ops "Describe" true -}}
{{- $_ := set $ops "Write" true -}}
{{- $_ := set $topics $source.topic $ops -}}
{{- $group := default (include "ksvc.kafkaConsumerGroup" (dict "root" $ "key" $key)) $source.consumerGroup -}}
{{- $_ := set $groups $group true -}}
{{- end -}}
{{- $notificationTopics := dict -}}
{{- include "ksvc.collectObjectBucketNotificationTopics" (dict "root" . "topics" $notificationTopics) -}}
{{- range $topic, $_ := $notificationTopics -}}
{{- $ops := index $topics $topic | default dict -}}
{{- $_ := set $ops "Write" true -}}
{{- $_ := set $ops "Describe" true -}}
{{- $_ := set $topics $topic $ops -}}
{{- end -}}
{{- range $key, $entry := (.Values.kafka.topics | default dict) -}}
{{- if and (kindIs "map" $entry) $entry.topic -}}
{{- $ops := index $topics $entry.topic | default dict -}}
{{- $_ := set $ops "Write" true -}}
{{- $_ := set $ops "Describe" true -}}
{{- $_ := set $topics $entry.topic $ops -}}
{{- end -}}
{{- end -}}
{{- $acls := list -}}
{{- range $topic, $ops := $topics -}}
{{- $operations := list -}}
{{- if hasKey $ops "Read" -}}
{{- $operations = list "Read" "Describe" "Write" -}}
{{- else -}}
{{- if hasKey $ops "Write" -}}
{{- $operations = append $operations "Write" -}}
{{- end -}}
{{- if hasKey $ops "Describe" -}}
{{- $operations = append $operations "Describe" -}}
{{- end -}}
{{- end -}}
{{- $acls = append $acls (dict
      "type" "allow"
      "resource" (dict "type" "topic" "name" $topic "patternType" "literal")
      "operations" $operations
      "host" "*") -}}
{{- end -}}
{{- range $group, $_ := $groups -}}
{{- $acls = append $acls (dict
      "type" "allow"
      "resource" (dict "type" "group" "name" $group "patternType" "literal")
      "operations" (list "Read")
      "host" "*") -}}
{{- end -}}
apiVersion: cluster.redpanda.com/v1alpha2
kind: User
metadata:
  name: {{ include "ksvc.kafkaUserName" . }}
  namespace: {{ .Release.Namespace }}
  labels:
    {{- include "ksvc.labels" . | nindent 4 }}
spec:
  cluster:
    clusterRef:
      name: {{ include "ksvc.kafkaClusterName" . }}
  authentication:
    type: scram-sha-512
    password:
      valueFrom:
        secretKeyRef:
          name: {{ include "ksvc.kafkaUserSecretName" . }}
          key: password
  authorization:
    type: simple
    acls:
      {{- toYaml $acls | nindent 6 }}
{{- end }}
