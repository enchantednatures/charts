{{/*
ksvc.kafkaTopicPartition — Record one source or notification's requested
partition count for a managed Kafka topic. Explicit per-entry values win over
the cluster default; conflicting explicit values for the same topic fail with
the two offending paths.
Context: dict with topics, explicit, topic, path, hasPartitions, partitions,
and default.
*/}}
{{- define "ksvc.kafkaTopicPartition" -}}
{{- $topics := .topics -}}
{{- $explicit := .explicit -}}
{{- $topic := .topic -}}
{{- if $topic -}}
{{- if not (hasKey $topics $topic) -}}
{{- $_ := set $topics $topic (int .default) -}}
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
{{- $_ := set $topics $topic $partitions -}}
{{- end -}}
{{- end -}}
{{- end -}}
{{- end -}}

{{- /* ksvc.class.kafkaTopics renders one topic CR per distinct source or bucket-notification topic. */ -}}
{{- define "ksvc.class.kafkaTopics" -}}
{{- $cluster := .Values.kafka.cluster -}}
{{- if and $cluster.enabled $cluster.topics.create -}}
{{- $topics := dict -}}
{{- $explicit := dict -}}
{{- $defaultPartitions := int $cluster.topics.partitions -}}
{{- range $key, $source := .Values.kafka.sources -}}
{{- if $source.topic -}}
{{- include "ksvc.kafkaTopicPartition" (dict
  "topics" $topics
  "explicit" $explicit
  "topic" $source.topic
  "path" (printf "kafka.sources.%s.partitions" $key)
  "hasPartitions" (hasKey $source "partitions")
  "partitions" $source.partitions
  "default" $defaultPartitions) -}}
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
  "default" $defaultPartitions) -}}
{{- end -}}
{{- end -}}
{{- end -}}
{{- $first := true -}}
{{- range $topic, $partitions := $topics -}}
{{- if not $first }}
---
{{ end -}}
{{- $first = false -}}
{{- if eq $cluster.provider "redpanda" -}}
{{- include "ksvc.class.kafkaRedpandaTopic" (dict "root" $ "topic" $topic "partitions" $partitions) -}}
{{- else -}}
{{- include "ksvc.class.kafkaStrimziTopic" (dict "root" $ "topic" $topic "partitions" $partitions "name" (include "ksvc.kafkaTopicName" $topic)) -}}
{{- end -}}
{{- end -}}
{{- end -}}
{{- end }}
