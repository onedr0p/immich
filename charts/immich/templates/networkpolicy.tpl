{{- define "immich.networkPolicy.cidr" -}}
{{ . }}/{{ ternary "128" "32" (contains ":" .) }}
{{- end -}}

{{- define "immich.networkPolicy.calicoSelector" -}}
{{- $labels := list "projectcalico.org/orchestrator == 'k8s'" }}
{{- range $key, $value := . }}
{{- $labels = append $labels (printf "%s == '%s'" $key $value) }}
{{- end }}
{{- join " && " $labels }}
{{- end -}}

{{- define "immich.networkPolicy.ciliumLabels" -}}
k8s:io.kubernetes.pod.namespace: {{ .namespace | quote }}
{{- range $key, $value := .podSelector }}
{{ $key | quote }}: {{ $value | quote }}
{{- end }}
{{- end -}}

{{- define "immich.networkPolicy.default" -}}
{{- $root := .root }}
{{- range $index, $server := .servers }}
{{- if $index }}
---
{{- end }}
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: {{ include "immich.componentName" (dict "context" $root "suffix" .component) }}
  namespace: {{ $root.Release.Namespace }}
  labels:
    {{- include "immich.labels" $root | nindent 4 }}
    app.kubernetes.io/component: {{ .component }}
spec:
  podSelector:
    matchLabels:
      {{- toYaml .labels | nindent 6 }}
  policyTypes:
    - Ingress
    - Egress
  {{- with .ports }}
  ingress:
    - ports:
        {{- range . }}
        - port: {{ . }}
          protocol: TCP
        {{- end }}
  {{- else }}
  ingress: []
  {{- end }}
  egress:
    {{- include "immich.networkPolicy.defaultDNSEgress" $.dns | nindent 4 }}
    {{- range list $.postgres $.redis }}
    - to:
        - namespaceSelector:
            matchLabels:
              kubernetes.io/metadata.name: {{ .namespace | quote }}
          {{- with .podSelector }}
          podSelector:
            matchLabels:
              {{- toYaml . | nindent 14 }}
          {{- end }}
      ports:
        - port: {{ .port }}
          protocol: TCP
    {{- end }}
    {{- if $root.Values.machineLearning.enabled }}
    - to:
        - podSelector:
            matchLabels:
              {{- toYaml $.machineLearning | nindent 14 }}
      ports:
        - port: 3003
          protocol: TCP
    {{- end }}
    {{- with $.egressPorts }}
    {{- include "immich.networkPolicy.defaultPortsEgress" . | nindent 4 }}
    {{- end }}
{{- end }}
{{- if $root.Values.machineLearning.enabled }}
---
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: {{ include "immich.machineLearningName" $root }}
  namespace: {{ $root.Release.Namespace }}
  labels:
    {{- include "immich.labels" $root | nindent 4 }}
    app.kubernetes.io/component: machine-learning
spec:
  podSelector:
    matchLabels:
      {{- toYaml .machineLearning | nindent 6 }}
  policyTypes:
    - Ingress
    - Egress
  ingress:
    - from:
        {{- range .clients }}
        - podSelector:
            matchLabels:
              {{- toYaml . | nindent 14 }}
        {{- end }}
      ports:
        - port: 3003
          protocol: TCP
  egress:
    {{- include "immich.networkPolicy.defaultDNSEgress" .dns | nindent 4 }}
    {{- with .egressPorts }}
    {{- include "immich.networkPolicy.defaultPortsEgress" . | nindent 4 }}
    {{- end }}
{{- end }}
{{- end -}}

{{- define "immich.networkPolicy.defaultDNSEgress" -}}
- to:
    - namespaceSelector:
        matchLabels:
          kubernetes.io/metadata.name: {{ .namespace | quote }}
      podSelector:
        matchLabels:
          {{- toYaml .podSelector | nindent 10 }}
    {{- range .nodeLocalAddresses }}
    - ipBlock:
        cidr: {{ include "immich.networkPolicy.cidr" . | quote }}
    {{- end }}
  ports:
    - port: 53
      protocol: UDP
    - port: 53
      protocol: TCP
{{- end -}}

{{- define "immich.networkPolicy.defaultPortsEgress" -}}
- ports:
    {{- range . }}
    - port: {{ . }}
      protocol: TCP
    {{- end }}
{{- end -}}

{{- define "immich.networkPolicy.cilium" -}}
{{- $root := .root }}
{{- range $index, $server := .servers }}
{{- if $index }}
---
{{- end }}
apiVersion: cilium.io/v2
kind: CiliumNetworkPolicy
metadata:
  name: {{ include "immich.componentName" (dict "context" $root "suffix" .component) }}
  namespace: {{ $root.Release.Namespace }}
  labels:
    {{- include "immich.labels" $root | nindent 4 }}
    app.kubernetes.io/component: {{ .component }}
spec:
  endpointSelector:
    matchLabels:
      {{- toYaml .labels | nindent 6 }}
  ingress:
    {{- with .ports }}
    - fromEntities:
        - all
      toPorts:
        - ports:
            {{- range . }}
            - port: {{ . | quote }}
              protocol: TCP
            {{- end }}
    {{- else }}
    - {}
    {{- end }}
  egress:
    {{- include "immich.networkPolicy.ciliumDNSEgress" $.dns | nindent 4 }}
    {{- range list $.postgres $.redis }}
    - toEndpoints:
        - matchLabels:
            {{- include "immich.networkPolicy.ciliumLabels" . | nindent 12 }}
      toPorts:
        - ports:
            - port: {{ .port | quote }}
              protocol: TCP
    {{- end }}
    {{- if $root.Values.machineLearning.enabled }}
    - toEndpoints:
        - matchLabels:
            {{- toYaml $.machineLearning | nindent 12 }}
      toPorts:
        - ports:
            - port: "3003"
              protocol: TCP
    {{- end }}
    {{- with $.egressPorts }}
    {{- include "immich.networkPolicy.ciliumPortsEgress" . | nindent 4 }}
    {{- end }}
{{- end }}
{{- if $root.Values.machineLearning.enabled }}
---
apiVersion: cilium.io/v2
kind: CiliumNetworkPolicy
metadata:
  name: {{ include "immich.machineLearningName" $root }}
  namespace: {{ $root.Release.Namespace }}
  labels:
    {{- include "immich.labels" $root | nindent 4 }}
    app.kubernetes.io/component: machine-learning
spec:
  endpointSelector:
    matchLabels:
      {{- toYaml .machineLearning | nindent 6 }}
  ingress:
    - fromEndpoints:
        {{- range .clients }}
        - matchLabels:
            {{- toYaml . | nindent 12 }}
        {{- end }}
      toPorts:
        - ports:
            - port: "3003"
              protocol: TCP
  egress:
    {{- include "immich.networkPolicy.ciliumDNSEgress" .dns | nindent 4 }}
    {{- with .egressPorts }}
    {{- include "immich.networkPolicy.ciliumPortsEgress" . | nindent 4 }}
    {{- end }}
{{- end }}
{{- end -}}

{{- define "immich.networkPolicy.ciliumDNSPorts" -}}
- ports:
    - port: "53"
      protocol: UDP
    - port: "53"
      protocol: TCP
{{- end -}}

{{- define "immich.networkPolicy.ciliumDNSEgress" -}}
- toEndpoints:
    - matchLabels:
        {{- include "immich.networkPolicy.ciliumLabels" . | nindent 8 }}
  toPorts:
    {{- include "immich.networkPolicy.ciliumDNSPorts" . | nindent 4 }}
{{- if .nodeLocalAddresses }}
- toEntities:
    - host
  toPorts:
    {{- include "immich.networkPolicy.ciliumDNSPorts" . | nindent 4 }}
{{- end }}
{{- end -}}

{{- define "immich.networkPolicy.ciliumPortsEgress" -}}
- toEntities:
    - all
  toPorts:
    - ports:
        {{- range . }}
        - port: {{ . | quote }}
          protocol: TCP
        {{- end }}
{{- end -}}

{{- define "immich.networkPolicy.calico" -}}
{{- $root := .root }}
{{- range $index, $server := .servers }}
{{- if $index }}
---
{{- end }}
apiVersion: projectcalico.org/v3
kind: NetworkPolicy
metadata:
  name: {{ include "immich.componentName" (dict "context" $root "suffix" .component) }}
  namespace: {{ $root.Release.Namespace }}
  labels:
    {{- include "immich.labels" $root | nindent 4 }}
    app.kubernetes.io/component: {{ .component }}
spec:
  selector: {{ include "immich.networkPolicy.calicoSelector" .labels | quote }}
  types:
    - Ingress
    - Egress
  {{- with .ports }}
  ingress:
    - action: Allow
      protocol: TCP
      destination:
        ports:
          {{- range . }}
          - {{ . }}
          {{- end }}
  {{- else }}
  ingress: []
  {{- end }}
  egress:
    {{- include "immich.networkPolicy.calicoDNSEgress" $.dns | trim | nindent 4 }}
    {{- range list $.postgres $.redis }}
    - action: Allow
      protocol: TCP
      destination:
        namespaceSelector: {{ printf "kubernetes.io/metadata.name == '%s'" .namespace | quote }}
        selector: {{ include "immich.networkPolicy.calicoSelector" .podSelector | quote }}
        ports:
          - {{ .port }}
    {{- end }}
    {{- if $root.Values.machineLearning.enabled }}
    - action: Allow
      protocol: TCP
      destination:
        selector: {{ include "immich.networkPolicy.calicoSelector" $.machineLearning | quote }}
        ports:
          - 3003
    {{- end }}
    {{- with $.egressPorts }}
    {{- include "immich.networkPolicy.calicoPortsEgress" . | nindent 4 }}
    {{- end }}
{{- end }}
{{- if $root.Values.machineLearning.enabled }}
---
apiVersion: projectcalico.org/v3
kind: NetworkPolicy
metadata:
  name: {{ include "immich.machineLearningName" $root }}
  namespace: {{ $root.Release.Namespace }}
  labels:
    {{- include "immich.labels" $root | nindent 4 }}
    app.kubernetes.io/component: machine-learning
spec:
  selector: {{ include "immich.networkPolicy.calicoSelector" .machineLearning | quote }}
  types:
    - Ingress
    - Egress
  ingress:
    {{- range .clients }}
    - action: Allow
      protocol: TCP
      source:
        selector: {{ include "immich.networkPolicy.calicoSelector" . | quote }}
      destination:
        ports:
          - 3003
    {{- end }}
  egress:
    {{- include "immich.networkPolicy.calicoDNSEgress" .dns | trim | nindent 4 }}
    {{- with .egressPorts }}
    {{- include "immich.networkPolicy.calicoPortsEgress" . | nindent 4 }}
    {{- end }}
{{- end }}
{{- end -}}

{{- define "immich.networkPolicy.calicoDNSEgress" -}}
{{- range $protocol := list "UDP" "TCP" }}
- action: Allow
  protocol: {{ $protocol }}
  destination:
    namespaceSelector: {{ printf "kubernetes.io/metadata.name == '%s'" $.namespace | quote }}
    selector: {{ include "immich.networkPolicy.calicoSelector" $.podSelector | quote }}
    ports:
      - 53
{{- range $.nodeLocalAddresses }}
- action: Allow
  protocol: {{ $protocol }}
  destination:
    nets:
      - {{ include "immich.networkPolicy.cidr" . | quote }}
    ports:
      - 53
{{- end }}
{{- end }}
{{- end -}}

{{- define "immich.networkPolicy.calicoPortsEgress" -}}
- action: Allow
  protocol: TCP
  destination:
    ports:
      {{- range . }}
      - {{ . }}
      {{- end }}
{{- end -}}

{{- if .Values.networkPolicy.enabled }}
{{- $np := .Values.networkPolicy }}
{{- $type := $np.type }}
{{- if eq $type "auto" }}
{{- $type = "default" }}
{{- if .Capabilities.APIVersions.Has "cilium.io/v2/CiliumNetworkPolicy" }}
{{- $type = "cilium" }}
{{- else if .Capabilities.APIVersions.Has "projectcalico.org/v3/NetworkPolicy" }}
{{- $type = "calico" }}
{{- end }}
{{- end }}
{{- $selector := include "immich.selectorLabels" . | fromYaml }}
{{- $serverLabels := merge (dict "app.kubernetes.io/component" "server") $selector }}
{{- $servers := list (dict "component" "server" "labels" $serverLabels "ports" (.Values.monitoring.metrics.enabled | ternary (list 2283 8081 8082) (list 2283))) }}
{{- $clients := list $serverLabels }}
{{- if .Values.microservices.enabled }}
{{- $microservicesLabels := merge (dict "app.kubernetes.io/component" "microservices") $selector }}
{{- $servers = list
  (dict "component" "server" "labels" $serverLabels "ports" (.Values.monitoring.metrics.enabled | ternary (list 2283 8081) (list 2283)))
  (dict "component" "microservices" "labels" $microservicesLabels "ports" (.Values.monitoring.metrics.enabled | ternary (list 8082) list))
}}
{{- $clients = append $clients $microservicesLabels }}
{{- end }}
{{- $context := dict
  "root" .
  "servers" $servers
  "clients" (append $clients (dict "app.kubernetes.io/instance" .Release.Name "app.kubernetes.io/component" "test"))
  "machineLearning" (merge (dict "app.kubernetes.io/component" "machine-learning") $selector)
  "egressPorts" $np.egressPorts
  "dns" (dict "namespace" $np.dns.namespace "podSelector" ($np.dns.podSelector | default (dict "k8s-app" "kube-dns")) "nodeLocalAddresses" $np.dns.nodeLocalAddresses)
  "postgres" (dict "namespace" ($np.postgres.namespace | default .Release.Namespace) "podSelector" $np.postgres.podSelector "port" (int $np.postgres.port))
  "redis" (dict "namespace" ($np.redis.namespace | default .Release.Namespace) "podSelector" $np.redis.podSelector "port" (int ($np.redis.port | default .Values.redis.port)))
}}
{{- include (printf "immich.networkPolicy.%s" $type) $context }}
{{- with $np.extraEgress }}
---
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: {{ include "immich.componentName" (dict "context" $ "suffix" "extra-egress") }}
  namespace: {{ $.Release.Namespace }}
  labels:
    {{- include "immich.labels" $ | nindent 4 }}
spec:
  podSelector:
    matchLabels:
      {{- toYaml $selector | nindent 6 }}
  policyTypes:
    - Egress
  egress:
    {{- toYaml . | nindent 4 }}
{{- end }}
{{- end }}
