{{- $components := list (dict "name" "server" "values" .Values.server) -}}
{{- if .Values.machineLearning.enabled -}}
{{- $components = append $components (dict "name" "machine-learning" "values" .Values.machineLearning) -}}
{{- end -}}
{{- range $components }}
{{- $pdb := .values.podDisruptionBudget }}
{{- if and $pdb.enabled (gt (int .values.replicas) 1) }}
---
apiVersion: policy/v1
kind: PodDisruptionBudget
metadata:
  name: {{ include "immich.componentName" (dict "context" $ "suffix" .name) }}
  namespace: {{ $.Release.Namespace }}
  labels:
    {{- include "immich.labels" $ | nindent 4 }}
    app.kubernetes.io/component: {{ .name }}
spec:
  {{- if $pdb.minAvailable }}
  minAvailable: {{ $pdb.minAvailable }}
  {{- else }}
  maxUnavailable: {{ $pdb.maxUnavailable }}
  {{- end }}
  unhealthyPodEvictionPolicy: AlwaysAllow
  selector:
    matchLabels:
      {{- include "immich.selectorLabels" $ | nindent 6 }}
      app.kubernetes.io/component: {{ .name }}
{{- end }}
{{- end }}
