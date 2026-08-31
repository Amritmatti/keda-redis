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

{{- define "keda-redis-demo.redisAddress" -}}
{{- if .Values.redis.address -}}
{{- .Values.redis.address -}}
{{- else -}}
{{- printf "%s-redis:6379" (include "keda-redis-demo.fullname" .) -}}
{{- end -}}
{{- end -}}

{{- define "keda-redis-demo.secretName" -}}
{{- printf "%s-redis-auth" (include "keda-redis-demo.fullname" .) -}}
{{- end -}}
