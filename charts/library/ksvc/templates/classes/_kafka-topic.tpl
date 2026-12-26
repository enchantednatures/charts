{{- /* ksvc.class.kafkaTopics renders one topic CR per distinct source, bucket-notification, or kafka.topics publish topic. */ -}}
{{- define "ksvc.class.kafkaTopics" -}}
{{- $root := . -}}
{{- $cluster := .Values.kafka.cluster -}}
{{- if and $cluster.enabled $cluster.topics.create -}}
{{- $defaultPartitions := int $cluster.topics.partitions -}}
{{- $defaultReplicationFactor := int (include "ksvc.kafkaTopicReplicationFactor" $root) -}}
{{- $topics := dict -}}
{{- range $key, $source := .Values.kafka.sources -}}
{{- if $source.topic -}}
{{- $_ := set $topics $source.topic (dict "partitions" $defaultPartitions "replicationFactor" $defaultReplicationFactor) -}}
{{- end -}}
{{- end -}}
{{- $notificationTopics := dict -}}
{{- include "ksvc.collectObjectBucketNotificationTopics" (dict "root" $root "topics" $notificationTopics) -}}
{{- range $topic, $_ := $notificationTopics -}}
{{- $_ := set $topics $topic (dict "partitions" $defaultPartitions "replicationFactor" $defaultReplicationFactor) -}}
{{- end -}}
{{- $publishTopics := .Values.kafka.topics | default dict -}}
{{- if kindIs "map" $publishTopics -}}
{{- range $key, $entry := $publishTopics -}}
{{- if and (kindIs "map" $entry) $entry.topic -}}
{{- $partitions := int ($entry.partitions | default $defaultPartitions) -}}
{{- $replicationFactor := int (include "ksvc.kafkaTopicReplicationFactorFor" (dict "root" $root "replicationFactor" $entry.replicationFactor)) -}}
{{- $_ := set $topics $entry.topic (dict "partitions" $partitions "replicationFactor" $replicationFactor) -}}
{{- end -}}
{{- end -}}
{{- end -}}
{{- $first := true -}}
{{- range $topic, $config := $topics -}}
{{- if not $first }}
---
{{ end -}}
{{- $first = false -}}
{{- if eq $cluster.provider "redpanda" -}}
{{- include "ksvc.class.kafkaRedpandaTopic" (dict "root" $root "topic" $topic "partitions" (index $config "partitions") "replicationFactor" (index $config "replicationFactor")) -}}
{{- else -}}
{{- include "ksvc.class.kafkaStrimziTopic" (dict "root" $root "topic" $topic "name" (include "ksvc.kafkaTopicName" $topic) "partitions" (index $config "partitions") "replicationFactor" (index $config "replicationFactor")) -}}
{{- end -}}
{{- end -}}
{{- end -}}
{{- end }}
