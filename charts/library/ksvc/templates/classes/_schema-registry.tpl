{{/*
ksvc.class.kafkaSchemaRegistryConfig — Render non-secret connection metadata for
an external/existing schema registry. Existing Secrets are referenced by name
and key only; no credential values are accepted or rendered.
Expects the top-level chart context ($ / .).
*/}}
{{- define "ksvc.class.kafkaSchemaRegistryConfig" -}}
{{- $sr := .Values.kafka.schemaRegistry -}}
{{- $auth := $sr.auth -}}
{{- $tls := $sr.tls -}}
apiVersion: v1
kind: ConfigMap
metadata:
  name: {{ include "ksvc.kafkaSchemaRegistryConfigName" . }}
  namespace: {{ .Release.Namespace }}
  labels:
    {{- include "ksvc.labels" . | nindent 4 }}
    app.kubernetes.io/component: schema-registry-connection
data:
  endpoint: {{ $sr.endpoint | toString | trim | quote }}
  compatibility: {{ $sr.compatibility | toString | quote }}
  {{- if and $auth.enabled $auth.existingSecret.name }}
  auth.existingSecret.name: {{ $auth.existingSecret.name | toString | quote }}
  auth.tokenKey: {{ $auth.tokenKey | toString | quote }}
  {{- end }}
  {{- if $tls.enabled }}
  {{- if $tls.caCertSecret }}
  tls.caCertSecret: {{ $tls.caCertSecret | toString | quote }}
  tls.caCertKey: {{ $tls.caCertKey | toString | quote }}
  {{- end }}
  {{- if $tls.certSecret }}
  tls.certSecret: {{ $tls.certSecret | toString | quote }}
  tls.certKey: {{ $tls.certKey | toString | quote }}
  {{- end }}
  {{- if $tls.keySecret }}
  tls.keySecret: {{ $tls.keySecret | toString | quote }}
  tls.keyKey: {{ $tls.keyKey | toString | quote }}
  {{- end }}
  {{- end }}
{{- end }}
