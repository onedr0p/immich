apiVersion: v1
kind: Service
metadata:
  name: {{ include "immich.serverName" . }}
  namespace: {{ .Release.Namespace }}
  labels:
    {{- include "immich.labels" . | nindent 4 }}
    app.kubernetes.io/component: server
  {{- with .Values.server.service.annotations }}
  annotations:
    {{- toYaml . | nindent 4 }}
  {{- end }}
spec:
  type: {{ .Values.server.service.type }}
  ports:
    - name: http
      port: {{ .Values.server.service.port }}
      targetPort: http
      protocol: TCP
      appProtocol: kubernetes.io/ws
  selector:
    {{- include "immich.selectorLabels" . | nindent 4 }}
    app.kubernetes.io/component: server
{{- if .Values.monitoring.metrics.enabled }}
---
apiVersion: v1
kind: Service
metadata:
  name: {{ include "immich.componentName" (dict "context" . "suffix" "server-metrics") }}
  namespace: {{ .Release.Namespace }}
  labels:
    {{- include "immich.labels" . | nindent 4 }}
    app.kubernetes.io/component: metrics
spec:
  type: ClusterIP
  ports:
    - name: api-metrics
      port: 8081
      targetPort: api-metrics
      protocol: TCP
    {{- if not .Values.microservices.enabled }}
    - name: worker-metrics
      port: 8082
      targetPort: worker-metrics
      protocol: TCP
    {{- end }}
  selector:
    {{- include "immich.selectorLabels" . | nindent 4 }}
    app.kubernetes.io/component: server
{{- end }}
{{- if and .Values.monitoring.metrics.enabled .Values.microservices.enabled }}
---
apiVersion: v1
kind: Service
metadata:
  name: {{ include "immich.componentName" (dict "context" . "suffix" "microservices-metrics") }}
  namespace: {{ .Release.Namespace }}
  labels:
    {{- include "immich.labels" . | nindent 4 }}
    app.kubernetes.io/component: metrics
spec:
  type: ClusterIP
  ports:
    - name: worker-metrics
      port: 8082
      targetPort: worker-metrics
      protocol: TCP
  selector:
    {{- include "immich.selectorLabels" . | nindent 4 }}
    app.kubernetes.io/component: microservices
{{- end }}
{{- if .Values.machineLearning.enabled }}
---
apiVersion: v1
kind: Service
metadata:
  name: {{ include "immich.machineLearningName" . }}
  namespace: {{ .Release.Namespace }}
  labels:
    {{- include "immich.labels" . | nindent 4 }}
    app.kubernetes.io/component: machine-learning
spec:
  type: ClusterIP
  ports:
    - name: http
      port: {{ .Values.machineLearning.service.port }}
      targetPort: http
      protocol: TCP
  selector:
    {{- include "immich.selectorLabels" . | nindent 4 }}
    app.kubernetes.io/component: machine-learning
{{- end }}
