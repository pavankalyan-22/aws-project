#!/usr/bin/env bash
set -euo pipefail

# Used by GitHub Actions after the initial Terraform deployment.
NEW_IMAGE_URI="${1:?usage: deploy.sh IMAGE_URI ASG_NAME PARAMETER_NAME}"
ASG_NAME="${2:?missing Auto Scaling group name}"
PARAMETER_NAME="${3:?missing SSM parameter name}"
REGION="${AWS_REGION:-us-east-1}"

PREVIOUS_IMAGE_URI=$(aws ssm get-parameter \
  --name "$PARAMETER_NAME" --region "$REGION" \
  --query 'Parameter.Value' --output text)

if [[ "$PREVIOUS_IMAGE_URI" == "$NEW_IMAGE_URI" ]]; then
  echo "Image is already current: $NEW_IMAGE_URI"
  exit 0
fi

echo "Previous image: $PREVIOUS_IMAGE_URI"
echo "New image: $NEW_IMAGE_URI"
aws ssm put-parameter --name "$PARAMETER_NAME" --region "$REGION" \
  --type String --overwrite --value "$NEW_IMAGE_URI" >/dev/null

if ! REFRESH_ID=$(aws autoscaling start-instance-refresh \
  --auto-scaling-group-name "$ASG_NAME" --region "$REGION" \
  --strategy Rolling \
  --preferences '{"MinHealthyPercentage":50,"InstanceWarmup":180,"SkipMatching":false}' \
  --query 'InstanceRefreshId' --output text); then
  echo "Could not start refresh. Restoring the previous image parameter." >&2
  aws ssm put-parameter --name "$PARAMETER_NAME" --region "$REGION" \
    --type String --overwrite --value "$PREVIOUS_IMAGE_URI" >/dev/null
  exit 1
fi

echo "Instance refresh started: $REFRESH_ID"
for attempt in $(seq 1 80); do
  STATUS=$(aws autoscaling describe-instance-refreshes \
    --auto-scaling-group-name "$ASG_NAME" --instance-refresh-ids "$REFRESH_ID" \
    --region "$REGION" --query 'InstanceRefreshes[0].Status' --output text)
  echo "Refresh status ($attempt/80): $STATUS"
  case "$STATUS" in
    Successful)
      echo "Release completed. Previous image for rollback: $PREVIOUS_IMAGE_URI"
      exit 0
      ;;
    Failed|Cancelled|RollbackSuccessful|RollbackFailed)
      echo "Release failed. Restoring previous image URI and starting recovery." >&2
      aws ssm put-parameter --name "$PARAMETER_NAME" --region "$REGION" \
        --type String --overwrite --value "$PREVIOUS_IMAGE_URI" >/dev/null
      aws autoscaling start-instance-refresh \
        --auto-scaling-group-name "$ASG_NAME" --region "$REGION" \
        --strategy Rolling \
        --preferences '{"MinHealthyPercentage":50,"InstanceWarmup":180,"SkipMatching":false}' \
        --query 'InstanceRefreshId' --output text || true
      exit 1
      ;;
  esac
  sleep 30
done

echo "Refresh did not finish in 40 minutes. Inspect it before starting another release." >&2
aws ssm put-parameter --name "$PARAMETER_NAME" --region "$REGION" \
  --type String --overwrite --value "$PREVIOUS_IMAGE_URI" >/dev/null
aws autoscaling cancel-instance-refresh \
  --auto-scaling-group-name "$ASG_NAME" --region "$REGION" >/dev/null || true
exit 1
