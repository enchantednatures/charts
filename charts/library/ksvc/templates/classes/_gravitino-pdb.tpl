{{/*
ksvc.class.gravitinoPdb — Optional PodDisruptionBudget for the Gravitino
Deployment. Validators enforce that exactly one of minAvailable /
maxUnavailable is set when enabled.
*/}}
{{- define "ksvc.class.gravitinoPdb" -}}
{{- $g := .Values.lakehouse.gravitino -}}
apiVersion: policy/v1
kind: PodDisruptionBudget
metadata:
  name: {{ include "ksvc.gravitinoName" . }}
  namespace: {{ .Release.Namespace }}
  labels:
    {{- include "ksvc.gravitinoLabels" . | nindent 4 }}
  {{- $globalAnnotations := include "ksvc.annotations" . -}}
  {{- with $globalAnnotations }}
  annotations:
    {{- . | nindent 4 }}
  {{- end }}
spec:
  selector:
    matchLabels:
      {{- include "ksvc.gravitinoSelectorLabels" . | nindent 6 }}
  {{- if $g.podDisruptionBudget.minAvailable }}
  minAvailable: {{ $g.podDisruptionBudget.minAvailable }}
  {{- else }}
  maxUnavailable: {{ $g.podDisruptionBudget.maxUnavailable }}
  {{- end }}
{{- end }}
