{{/*
ksvc.class.dragonflyConnectionMap — Non-secret Dragonfly connection metadata
for service bindings. Credentials stay in the Secrets referenced by
dragonfly.authentication and are only referenced via secretKeyRef.
*/}}
{{- define "ksvc.class.dragonflyConnectionMap" -}}
{{- $host := include "ksvc.dragonflyHost" . -}}
{{- $tls := include "ksvc.dragonflyTLSEnabled" . -}}
apiVersion: v1
kind: ConfigMap
metadata:
  name: {{ include "ksvc.dragonflyConnectionName" . }}
  namespace: {{ .Release.Namespace }}
  labels:
    {{- include "ksvc.labels" . | nindent 4 }}
    app.kubernetes.io/component: cache
  {{- $globalAnnotations := include "ksvc.annotations" . -}}
  {{- with $globalAnnotations }}
  annotations:
    {{- . | nindent 4 }}
  {{- end }}
data:
  DRAGONFLY_HOST: {{ $host | quote }}
  DRAGONFLY_PORT: "6379"
  DRAGONFLY_TLS: {{ $tls | quote }}
{{- end }}
