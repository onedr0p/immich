{{- if .Values.monitoring.serviceMonitor.enabled -}}
{{- if not .Values.monitoring.metrics.enabled -}}
{{- fail "monitoring.serviceMonitor.enabled requires monitoring.metrics.enabled" -}}
{{- end -}}
apiVersion: monitoring.coreos.com/v1
kind: ServiceMonitor
metadata:
  name: {{ include "immich.serverName" . }}
  namespace: {{ .Release.Namespace }}
  labels:
    {{- include "immich.labels" . | nindent 4 }}
    app.kubernetes.io/component: metrics
    {{- with .Values.monitoring.serviceMonitor.labels }}
    {{- toYaml . | nindent 4 }}
    {{- end }}
spec:
  selector:
    matchLabels:
      {{- include "immich.selectorLabels" . | nindent 6 }}
      app.kubernetes.io/component: metrics
  endpoints:
    {{- range list "api-metrics" "worker-metrics" }}
    - port: {{ . }}
      path: /metrics
      interval: {{ $.Values.monitoring.serviceMonitor.interval }}
      scrapeTimeout: {{ $.Values.monitoring.serviceMonitor.scrapeTimeout }}
    {{- end }}
{{- end }}
