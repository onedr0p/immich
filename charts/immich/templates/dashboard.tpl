{{- if .Values.monitoring.dashboards.enabled -}}
{{- if not .Values.monitoring.metrics.enabled -}}
{{- fail "monitoring.dashboards.enabled requires monitoring.metrics.enabled" -}}
{{- end -}}
apiVersion: v1
kind: ConfigMap
metadata:
  name: {{ include "immich.componentName" (dict "context" . "suffix" "dashboard") }}
  namespace: {{ .Values.monitoring.dashboards.namespace | default .Release.Namespace }}
  labels:
    {{- include "immich.labels" . | nindent 4 }}
    app.kubernetes.io/component: metrics
    {{- if not .Values.monitoring.dashboards.grafanaOperator.enabled }}
    grafana_dashboard: "1"
    {{- end }}
    {{- with .Values.monitoring.dashboards.labels }}
    {{- toYaml . | nindent 4 }}
    {{- end }}
  {{- with .Values.monitoring.dashboards.annotations }}
  annotations:
    {{- toYaml . | nindent 4 }}
  {{- end }}
data:
  immich.json: |
    {{- .Files.Get "dashboards/immich.json" | nindent 4 }}
{{- end }}
