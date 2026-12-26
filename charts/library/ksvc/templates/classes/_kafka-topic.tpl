{{/*
ksvc.kafkaTopicPartition — Record one source or notification's requested
partition count for a managed Kafka topic. Explicit per-entry values win over
the cluster default; conflicting explicit values for the same topic fail with
the two offending paths.
Context: dict with topics, explicit, topic, path, hasPartitions, partitions,
default, and defaultReplicationFactor.
*/}}
{{- define "ksvc.kafkaTopicPartition" -}}
{{- $topics := .topics -}}
{{- $explicit := .explicit -}}
{{- $topic := .topic -}}
{{- if $topic -}}
{{- if not (hasKey $topics $topic) -}}
{{- $_ := set $topics $topic (dict "partitions" (int .default) "replicationFactor" (int .defaultReplicationFactor)) -}}
{{- end -}}
{{- if .hasPartitions -}}
{{- $partitions := int .partitions -}}
{{- if hasKey $explicit $topic -}}
{{- $previous := index $explicit $topic -}}
{{- if ne (int $previous.partitions) $partitions -}}
{{- fail (printf "conflicting partitions for Kafka topic %s: %s=%d and %s=%d; set the same explicit partitions on every entry that shares a topic" $topic $previous.path (int $previous.partitions) .path $partitions) -}}
{{- end -}}
{{- else -}}
{{- $_ := set $explicit $topic (dict "partitions" $partitions "path" .path) -}}
{{- $config := index $topics $topic -}}
{{- $_ := set $config "partitions" $partitions -}}
{{- $_ := set $topics $topic $config -}}
{{- end -}}
{{- end -}}
{{- end -}}
{{- end -}}

{{- /* ksvc.class.kafkaTopics renders one topic CR per distinct source, bucket-notification, or kafka.topics publish topic. */ -}}
{{- define "ksvc.class.kafkaTopics" -}}
{{- $root := . -}}
{{- $cluster := .Values.kafka.cluster -}}
{{- if and $cluster.enabled $cluster.topics.create -}}
{{- $defaultPartitions := int $cluster.topics.partitions -}}
{{- $defaultReplicationFactor := int (include "ksvc.kafkaTopicReplicationFactor" $root) -}}
{{- $topics := dict -}}
{{- $explicit := dict -}}
{{- range $key, $source := .Values.kafka.sources -}}
{{- if $source.topic -}}
{{- include "ksvc.kafkaTopicPartition" (dict
  "topics" $topics
  "explicit" $explicit
  "topic" $source.topic
  "path" (printf "kafka.sources.%s.partitions" $key)
  "hasPartitions" (hasKey $source "partitions")
  "partitions" $source.partitions
  "default" $defaultPartitions
  "defaultReplicationFactor" $defaultReplicationFactor) -}}
{{- end -}}
{{- end -}}
{{- range $bucketKey, $bucket := .Values.objectBuckets -}}
{{- $notifications := $bucket.notifications | default dict -}}
{{- $events := $notifications.events | default dict -}}
{{- if not $events -}}
{{- $events = $notifications -}}
{{- end -}}
{{- range $eventKey, $notification := $events -}}
{{- if and (kindIs "map" $notification) ($notification.enabled) -}}
{{- $topicName := include "ksvc.objectBucketNotificationTopicName" (dict "root" $ "bucketKey" $bucketKey "eventKey" $eventKey) -}}
{{- include "ksvc.kafkaTopicPartition" (dict
  "topics" $topics
  "explicit" $explicit
  "topic" $topicName
  "path" (printf "objectBuckets.%s.notifications.events.%s.partitions" $bucketKey $eventKey)
  "hasPartitions" (hasKey $notification "partitions")
  "partitions" $notification.partitions
  "default" $defaultPartitions
  "defaultReplicationFactor" $defaultReplicationFactor) -}}
{{- end -}}
{{- end -}}
{{- end -}}
{{- $publishTopics := .Values.kafka.topics | default dict -}}
{{- if kindIs "map" $publishTopics -}}
{{- range $key, $entry := $publishTopics -}}
{{- if and (kindIs "map" $entry) $entry.topic -}}
{{- $partitions := int ($entry.partitions | default $defaultPartitions) -}}
{{- $replicationFactor := int (include "ksvc.kafkaTopicReplicationFactorFor" (dict "root" $root "replicationFactor" $entry.replicationFactor)) -}}
{{- if not (hasKey $topics $entry.topic) -}}
{{- $_ := set $topics $entry.topic (dict "partitions" $partitions "replicationFactor" $replicationFactor) -}}
{{- else -}}
{{- $config := index $topics $entry.topic -}}
{{- if hasKey $explicit $entry.topic -}}
{{- $previous := index $explicit $entry.topic -}}
{{- if and (ne (int $previous.partitions) $partitions) (ne $partitions $defaultPartitions) -}}
{{- fail (printf "conflicting partitions for Kafka topic %s: %s=%d and kafka.topics.%s.partitions=%d; set the same explicit partitions on every entry that shares a topic" $entry.topic $previous.path (int $previous.partitions) $key $partitions) -}}
{{- end -}}
{{- else -}}
{{- if ne $partitions $defaultPartitions -}}
{{- $_ := set $config "partitions" $partitions -}}
{{- end -}}
{{- end -}}
{{- $_ := set $config "replicationFactor" $replicationFactor -}}
{{- $_ := set $topics $entry.topic $config -}}
{{- end -}}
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
