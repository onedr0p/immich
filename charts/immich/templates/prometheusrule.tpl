{{- if .Values.monitoring.prometheusRule.enabled -}}
{{- if not .Values.monitoring.serviceMonitor.enabled -}}
{{- fail "monitoring.prometheusRule.enabled requires monitoring.serviceMonitor.enabled" -}}
{{- end -}}
{{- $services := list (include "immich.componentName" (dict "context" . "suffix" "server-metrics")) -}}
{{- if .Values.microservices.enabled -}}
{{- $services = append $services (include "immich.componentName" (dict "context" . "suffix" "microservices-metrics")) -}}
{{- end -}}
apiVersion: monitoring.coreos.com/v1
kind: PrometheusRule
metadata:
  name: {{ include "immich.fullname" . }}
  namespace: {{ .Release.Namespace }}
  labels:
    {{- include "immich.labels" . | nindent 4 }}
    app.kubernetes.io/component: metrics
    {{- with .Values.monitoring.prometheusRule.labels }}
    {{- toYaml . | nindent 4 }}
    {{- end }}
  {{- with .Values.monitoring.prometheusRule.annotations }}
  annotations:
    {{- toYaml . | nindent 4 }}
  {{- end }}
spec:
  groups:
    - name: immich.metrics
      rules:
        {{- range $service := $services }}
        - alert: ImmichMetricsMissing
          expr: absent(up{namespace="{{ $.Release.Namespace }}", job="{{ $service }}"} == 1)
          for: {{ $.Values.monitoring.prometheusRule.metricsMissingFor }}
          labels:
            {{- include "immich.alertRuleLabels" (dict "context" $ "labels" (dict "severity" "critical" "namespace" $.Release.Namespace "job" $service)) | nindent 12 }}
          annotations:
            summary: >-
              Immich in {{ $.Release.Namespace }} sends no metrics from {{ $service }}
            description: >-
              Prometheus received no metrics from the {{ $service }} Service for {{ $.Values.monitoring.prometheusRule.metricsMissingFor }}.
              The pod is down, or Prometheus cannot connect to its metrics port.
              The other Immich alerts do not work without these metrics.
            {{- with $.Values.monitoring.prometheusRule.additionalRuleAnnotations }}
            {{- toYaml . | nindent 12 }}
            {{- end }}
        {{- end }}
    - name: immich.jobs
      rules:
        - alert: ImmichJobsFailing
          expr: >-
            (sum by (namespace, job, name) (increase(label_replace({__name__=~"immich_jobs_.+_failed_total"}, "name", "$1", "__name__", "immich_jobs_(.+)_failed_total")[15m:1m]))
            / sum by (namespace, job, name) (increase(label_replace(label_replace({__name__=~"immich_jobs_.+_(success|failed)_total"}, "result", "$1", "__name__", ".+_(success|failed)_total"), "name", "$1", "__name__", "immich_jobs_(.+)_(success|failed)_total")[15m:1m])) > 0.1)
            and on (namespace, job, name)
            (sum by (namespace, job, name) (increase(label_replace(label_replace({__name__=~"immich_jobs_.+_(success|failed)_total"}, "result", "$1", "__name__", ".+_(success|failed)_total"), "name", "$1", "__name__", "immich_jobs_(.+)_(success|failed)_total")[15m:1m])) >= 10)
          for: {{ .Values.monitoring.prometheusRule.jobsFailingFor }}
          labels:
            {{- include "immich.alertRuleLabels" (dict "context" $ "labels" (dict "severity" "warning")) | nindent 12 }}
          annotations:
            summary: >-
              Immich {{ "{{" }} $labels.name {{ "}}" }} jobs in {{ "{{" }} $labels.namespace {{ "}}" }} fail
            description: >-
              More than 10% of the {{ "{{" }} $labels.name {{ "}}" }} jobs failed, with at least 10 jobs in 15 minutes.
              Skipped jobs do not count. The server log has the reason.
              Make sure that machine learning runs and that Immich can read its storage.
            {{- with .Values.monitoring.prometheusRule.additionalRuleAnnotations }}
            {{- toYaml . | nindent 12 }}
            {{- end }}
        - alert: ImmichQueueStuck
          expr: >-
            (sum by (namespace, job, queue) (label_replace({__name__=~"immich_queues_.+_active", __name__!~"immich_queues_(integrity_check|storage_template_migration)_active"}, "queue", "$1", "__name__", "immich_queues_(.+)_active")) > 0)
            unless on (namespace, job, queue)
            (sum by (namespace, job, queue) (increase(label_replace({__name__=~"immich_queues_.+_completed_total"}, "queue", "$1", "__name__", "immich_queues_(.+)_completed_total")[5m:1m])) > 0)
          for: {{ .Values.monitoring.prometheusRule.queueStuckFor }}
          labels:
            {{- include "immich.alertRuleLabels" (dict "context" $ "labels" (dict "severity" "warning")) | nindent 12 }}
          annotations:
            summary: >-
              Immich queue {{ "{{" }} $labels.queue {{ "}}" }} in {{ "{{" }} $labels.namespace {{ "}}" }} is stuck
            description: >-
              The {{ "{{" }} $labels.queue {{ "}}" }} queue ran jobs for {{ .Values.monitoring.prometheusRule.queueStuckFor }} and finished none of them.
              Look at the queue on the job page of the Immich administration and at the server log.
              A restart of the pod that runs the background jobs starts the jobs again.
            {{- with .Values.monitoring.prometheusRule.additionalRuleAnnotations }}
            {{- toYaml . | nindent 12 }}
            {{- end }}
{{- end }}
