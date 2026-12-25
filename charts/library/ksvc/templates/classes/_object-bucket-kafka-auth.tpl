{{/*
ksvc.class.objectBucketKafkaAuthSecret — Render the shared Secret that supplies
the managed Kafka username to CephBucketTopic Kafka endpoints. The password is
never copied: Rook reads it from the managed KafkaUser/User password Secret.
*/}}
{{- define "ksvc.class.objectBucketKafkaAuthSecret" -}}
apiVersion: v1
kind: Secret
metadata:
  name: {{ include "ksvc.objectBucketKafkaAuthSecretName" . }}
  namespace: {{ .Release.Namespace }}
  labels:
    {{- include "ksvc.labels" . | nindent 4 }}
    app.kubernetes.io/component: object-bucket-notification
  {{- $globalAnnotations := include "ksvc.annotations" . -}}
  {{- with $globalAnnotations }}
  annotations:
    {{- . | nindent 4 }}
  {{- end }}
type: Opaque
stringData:
  user: {{ include "ksvc.kafkaUserName" . | quote }}
{{- end }}
