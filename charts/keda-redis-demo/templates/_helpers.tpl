{{- define "keda-redis-demo.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{- define "keda-redis-demo.fullname" -}}
{{- printf "%s" .Release.Name | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{- define "keda-redis-demo.labels" -}}
app.kubernetes.io/name: {{ include "keda-redis-demo.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
helm.sh/chart: {{ .Chart.Name }}-{{ .Chart.Version }}
{{- end -}}

{{/*
Redis address, FULLY QUALIFIED on purpose.

The KEDA operator runs in its own namespace (usually "keda") and resolves this
string from there, not from the workload's namespace -- a short "demo-redis"
resolves for the worker but gives the operator NXDOMAIN, and the ScaledObject
never gets its HPA. One FQDN is correct from both places.
*/}}
{{- define "keda-redis-demo.redisAddress" -}}
{{- if .Values.redis.address -}}
{{- .Values.redis.address -}}
{{- else -}}
{{- printf "%s-redis.%s.svc.cluster.local:6379" (include "keda-redis-demo.fullname" .) .Release.Namespace -}}
{{- end -}}
{{- end -}}

{{- define "keda-redis-demo.secretName" -}}
{{- printf "%s-redis-auth" (include "keda-redis-demo.fullname" .) -}}
{{- end -}}
