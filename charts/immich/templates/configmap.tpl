{{- $configuration := include "immich.configuration" . -}}
{{- if .Values.config }}
apiVersion: v1
kind: ConfigMap
metadata:
  name: {{ include "immich.configMapName" . }}
  namespace: {{ .Release.Namespace }}
  labels:
    {{- include "immich.labels" . | nindent 4 }}
data:
  config.yaml: |
    {{- $configuration | nindent 4 }}
{{- end }}
