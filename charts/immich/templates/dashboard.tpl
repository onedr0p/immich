{{- if .Values.metrics.dashboards.enabled -}}
{{- if not .Values.metrics.enabled -}}
{{- fail "metrics.dashboards.enabled requires metrics.enabled" -}}
{{- end -}}
apiVersion: v1
kind: ConfigMap
metadata:
  name: {{ include "immich.componentName" (dict "context" . "suffix" "dashboard") }}
  namespace: {{ .Values.metrics.dashboards.namespace | default .Release.Namespace }}
  labels:
    {{- include "immich.labels" . | nindent 4 }}
    app.kubernetes.io/component: metrics
    {{- if not .Values.metrics.dashboards.grafanaOperator.enabled }}
    grafana_dashboard: "1"
    {{- end }}
    {{- with .Values.metrics.dashboards.labels }}
    {{- toYaml . | nindent 4 }}
    {{- end }}
  {{- with .Values.metrics.dashboards.annotations }}
  annotations:
    {{- toYaml . | nindent 4 }}
  {{- end }}
data:
  immich.json: |
    {{- .Files.Get "dashboards/immich.json" | nindent 4 }}
{{- end }}
