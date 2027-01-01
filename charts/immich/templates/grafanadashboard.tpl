{{- if and .Values.metrics.dashboards.enabled .Values.metrics.dashboards.grafanaOperator.enabled -}}
{{- if not .Values.metrics.dashboards.grafanaOperator.matchLabels -}}
{{- fail "metrics.dashboards.grafanaOperator.matchLabels is required: the labels of the Grafana that imports the dashboard" -}}
{{- end -}}
apiVersion: grafana.integreatly.org/v1beta1
kind: GrafanaDashboard
metadata:
  name: {{ include "immich.componentName" (dict "context" . "suffix" "dashboard") }}
  namespace: {{ .Values.metrics.dashboards.namespace | default .Release.Namespace }}
  labels:
    {{- include "immich.labels" . | nindent 4 }}
    app.kubernetes.io/component: metrics
spec:
  allowCrossNamespaceImport: {{ .Values.metrics.dashboards.grafanaOperator.allowCrossNamespaceImport }}
  resyncPeriod: {{ .Values.metrics.dashboards.grafanaOperator.resyncPeriod | quote }}
  {{- with .Values.metrics.dashboards.grafanaOperator.folder }}
  folder: {{ . | quote }}
  {{- end }}
  instanceSelector:
    matchLabels:
      {{- toYaml .Values.metrics.dashboards.grafanaOperator.matchLabels | nindent 6 }}
  configMapRef:
    name: {{ include "immich.componentName" (dict "context" . "suffix" "dashboard") }}
    key: immich.json
{{- end }}
