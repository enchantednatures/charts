{{- /* Strimzi provider: KafkaNodePool + Kafka, KafkaTopic, and SCRAM KafkaUser. */ -}}
{{- define "ksvc.class.kafkaStrimzi" -}}
{{- $cluster := .Values.kafka.cluster -}}
{{- $name := include "ksvc.kafkaClusterName" . -}}
{{- $storageClass := $cluster.storage.storageClassName | default "" -}}
{{- $volume := dict "id" 0 "type" "persistent-claim" "size" $cluster.storage.size "deleteClaim" false "kraftMetadata" "shared" -}}
{{- if $storageClass -}}
{{- $_ := set $volume "class" $storageClass -}}
{{- end -}}
{{- $nodePoolSpec := dict
  "replicas" (int $cluster.replicas)
  "roles" (list "controller" "broker")
  "storage" (dict "type" "jbod" "volumes" (list $volume))
  "resources" $cluster.resources
-}}
{{- $nodePoolExtra := $cluster.strimzi.nodePoolExtraSpec | default dict -}}
{{- $nodePoolSpec = mustMergeOverwrite (deepCopy $nodePoolSpec) $nodePoolExtra -}}
{{- $authType := $cluster.auth.type | default "none" -}}
{{- $cm := $cluster.tls.certManager | default dict -}}
{{- $listenersCfg := $cluster.listeners | default dict -}}
{{- $plainPort := int ($listenersCfg.plainPort | default 9092) -}}
{{- $tlsPort := int ($listenersCfg.tlsPort | default 9093) -}}
{{- $plain := dict "name" "plain" "port" $plainPort "type" "internal" "tls" false -}}
{{- $listeners := list $plain -}}
{{- if $cluster.tls.enabled -}}
{{- $tlsListener := dict "name" "tls" "port" $tlsPort "type" "internal" "tls" true -}}
{{- if and $cm.clientAuth (ne $authType "scram") -}}
{{- $_ := set $tlsListener "authentication" (dict "type" "tls") -}}
{{- end -}}
{{- $listeners = append $listeners $tlsListener -}}
{{- end -}}
{{- if eq $authType "scram" -}}
{{- $auth := dict "type" "scram-sha-512" -}}
{{- range $listener := $listeners -}}
{{- $_ := set $listener "authentication" (deepCopy $auth) -}}
{{- end -}}
{{- end -}}
{{- $replicationFactor := int (include "ksvc.kafkaTopicReplicationFactor" .) -}}
{{- $minInSyncReplicas := int (include "ksvc.kafkaMinInSyncReplicas" .) -}}
{{- $config := dict
  "offsets.topic.replication.factor" $replicationFactor
  "transaction.state.log.replication.factor" $replicationFactor
  "transaction.state.log.min.isr" $minInSyncReplicas
  "default.replication.factor" $replicationFactor
  "min.insync.replicas" $minInSyncReplicas
-}}
{{- $kafkaSpec := dict "listeners" $listeners "config" $config -}}
{{- $version := $cluster.strimzi.version | default "" -}}
{{- if $version -}}
{{- $_ := set $kafkaSpec "version" $version -}}
{{- end -}}
{{- $metadataVersion := $cluster.strimzi.metadataVersion | default "" -}}
{{- if $metadataVersion -}}
{{- $_ := set $kafkaSpec "metadataVersion" $metadataVersion -}}
{{- end -}}
{{- if eq $authType "scram" -}}
{{- $_ := set $kafkaSpec "authorization" (dict "type" "simple") -}}
{{- end -}}
{{- $spec := dict
  "kafka" $kafkaSpec
  "entityOperator" (dict "topicOperator" (dict) "userOperator" (dict))
-}}
{{- if and $cluster.tls.enabled $cm.enabled -}}
{{- $clusterCa := dict
  "generateCertificateAuthority" false
  "type" "cert-manager"
  "certManager" (dict
    "issuerRef" (dict "name" (include "ksvc.kafkaCAIssuerName" .) "kind" "Issuer")
    "caCertRef" (dict "secretName" (include "ksvc.kafkaCASecretName" .) "certificate" "ca.crt")
  )
-}}
{{- $_ := set $spec "clusterCa" $clusterCa -}}
{{- if $cm.clientAuth -}}
{{- $_ := set $spec "clientsCa" (deepCopy $clusterCa) -}}
{{- end -}}
{{- end -}}
{{- $extraSpec := $cluster.strimzi.extraSpec | default dict -}}
{{- $spec = mustMergeOverwrite (deepCopy $spec) $extraSpec -}}
apiVersion: kafka.strimzi.io/v1
kind: KafkaNodePool
metadata:
  name: {{ printf "%s-dual-role" $name }}
  namespace: {{ .Release.Namespace }}
  labels:
    {{- include "ksvc.labels" . | nindent 4 }}
    strimzi.io/cluster: {{ $name }}
spec:
  {{- toYaml $nodePoolSpec | nindent 2 }}
---
apiVersion: kafka.strimzi.io/v1
kind: Kafka
metadata:
  name: {{ $name }}
  namespace: {{ .Release.Namespace }}
  labels:
    {{- include "ksvc.labels" . | nindent 4 }}
spec:
  {{- toYaml $spec | nindent 2 }}
{{- end }}

{{- define "ksvc.class.kafkaStrimziTopic" -}}
{{- $root := .root -}}
{{- $cluster := $root.Values.kafka.cluster -}}
{{- $name := .name -}}
{{- $topic := .topic -}}
{{- $partitions := $cluster.topics.partitions -}}
{{- if and (hasKey . "partitions") (not (kindIs "invalid" .partitions)) -}}
{{- $partitions = .partitions -}}
{{- end -}}
{{- $replicationFactor := include "ksvc.kafkaTopicReplicationFactor" $root -}}
{{- if and (hasKey . "replicationFactor") (not (kindIs "invalid" .replicationFactor)) -}}
{{- $replicationFactor = .replicationFactor -}}
{{- end -}}
apiVersion: kafka.strimzi.io/v1
kind: KafkaTopic
metadata:
  name: {{ $name }}
  namespace: {{ $root.Release.Namespace }}
  labels:
    {{- include "ksvc.labels" $root | nindent 4 }}
    strimzi.io/cluster: {{ include "ksvc.kafkaClusterName" $root }}
spec:
  partitions: {{ int $partitions }}
  replicas: {{ int $replicationFactor }}
  {{- if ne $topic $name }}
  topicName: {{ $topic }}
  {{- end }}
{{- end }}

{{- define "ksvc.class.kafkaStrimziUser" -}}
{{- $topics := dict -}}
{{- $groups := dict -}}
{{- $notificationTopics := dict -}}
{{- include "ksvc.collectObjectBucketNotificationTopics" (dict "root" . "topics" $notificationTopics) -}}
{{- range $key, $source := .Values.kafka.sources -}}
{{- $ops := index $topics $source.topic | default dict -}}
{{- $_ := set $ops "Read" true -}}
{{- $_ := set $ops "Describe" true -}}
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
{{- end }}
apiVersion: kafka.strimzi.io/v1
kind: KafkaUser
metadata:
  name: {{ include "ksvc.kafkaUserName" . }}
  namespace: {{ .Release.Namespace }}
  labels:
    {{- include "ksvc.labels" . | nindent 4 }}
    strimzi.io/cluster: {{ include "ksvc.kafkaClusterName" . }}
spec:
  authentication:
    type: scram-sha-512
  authorization:
    type: simple
    acls:
    {{- if or $topics $groups }}
      {{- range $topic, $ops := $topics }}
      - resource:
          type: topic
          name: {{ $topic }}
          patternType: literal
        operations:
          {{- if hasKey $ops "Read" }}
          - Read
          - Describe
          {{- if hasKey $ops "Write" }}
          - Write
          {{- end }}
          {{- else }}
          {{- if hasKey $ops "Write" }}
          - Write
          {{- end }}
          {{- if hasKey $ops "Describe" }}
          - Describe
          {{- end }}
          {{- end }}
        host: "*"
      {{- end }}
      {{- range $group, $_ := $groups }}
      - resource:
          type: group
          name: {{ $group }}
          patternType: literal
        operations:
          - Read
        host: "*"
      {{- end }}
    {{- else }}
      []
    {{- end }}
{{- end }}
