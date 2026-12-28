{{/*
ksvc.class.postgresConnectionMap — Non-secret PostgreSQL connection metadata
for service bindings. Credentials stay in the CNPG-generated <cluster>-app
Secret and are only referenced via secretKeyRef.
*/}}
{{- define "ksvc.class.postgresConnectionMap" -}}
{{- $host := include "ksvc.postgresPoolerHost" . -}}
{{- $sslMode := include "ksvc.postgresConnectionSslMode" . -}}
apiVersion: v1
kind: ConfigMap
metadata:
  name: {{ include "ksvc.postgresConnectionName" . }}
  namespace: {{ .Release.Namespace }}
  labels:
    {{- include "ksvc.labels" . | nindent 4 }}
    app.kubernetes.io/component: database
  {{- $globalAnnotations := include "ksvc.annotations" . -}}
  {{- with $globalAnnotations }}
  annotations:
    {{- . | nindent 4 }}
  {{- end }}
data:
  PGHOST: {{ $host | quote }}
  PGPORT: "5432"
  PGDATABASE: "app"
  PGSSLMODE: {{ $sslMode | quote }}
  DATABASE_URL: {{ printf "postgresql://%s:5432/app?sslmode=%s" $host $sslMode | quote }}
{{- end }}
