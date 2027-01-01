{{- if and .Values.monitoring.dashboards.enabled .Values.monitoring.dashboards.grafanaOperator.enabled -}}
{{- if not .Values.monitoring.dashboards.grafanaOperator.matchLabels -}}
{{- fail "monitoring.dashboards.grafanaOperator.matchLabels is required: the labels of the Grafana that imports the dashboard" -}}
{{- end -}}
apiVersion: grafana.integreatly.org/v1beta1
kind: GrafanaDashboard
metadata:
  name: {{ include "immich.componentName" (dict "context" . "suffix" "dashboard") }}
  namespace: {{ .Values.monitoring.dashboards.namespace | default .Release.Namespace }}
  labels:
    {{- include "immich.labels" . | nindent 4 }}
    app.kubernetes.io/component: metrics
spec:
  allowCrossNamespaceImport: {{ .Values.monitoring.dashboards.grafanaOperator.allowCrossNamespaceImport }}
  resyncPeriod: {{ .Values.monitoring.dashboards.grafanaOperator.resyncPeriod | quote }}
  {{- with .Values.monitoring.dashboards.grafanaOperator.folder }}
  folder: {{ . | quote }}
  {{- end }}
  instanceSelector:
    matchLabels:
      {{- toYaml .Values.monitoring.dashboards.grafanaOperator.matchLabels | nindent 6 }}
  configMapRef:
    name: {{ include "immich.componentName" (dict "context" . "suffix" "dashboard") }}
    key: immich.json
{{- end }}
