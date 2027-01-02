# Alibaba Token Plan

Comux follows one Alibaba subscription, the **Token Plan Personal**. This page lists the names it goes by and how its quota is read.

---

## Names

| Surface | Identifier | Note |
|---|---|---|
| Comux provider descriptor | `qwen` | Stable id; the row's internal key. |
| Comux display name | `Alibaba Token Plan` | What the user reads. |
| `bl` config profile | your own | Top-level key in `~/.bailian/config.json`. |
| Console (source of truth for quota) | [Token Plan Personal](https://modelstudio.console.alibabacloud.com/ap-southeast-1/subscription/token-plan/personal) | Where the numbers live. |

## How Comux gets the quota

`QwenPlanUsageProbe` runs the official console command:

```
bl console call --api "zeldaHttp.apikeyMgr./tokenplan/personal/api/v2/usage" \
  --data '{}' --output json
```

It uses the console session token (`~/.bailian/config.json`), **never the inference key**. A dead console session surfaces as `ProbeError.sessionExpired` with a hint on the row.

## Connecting the console — in-app (the durable path)

Alibaba is the first provider with a **CLI-auth adapter** (`AlibabaAccountAdapter`) rather than a config card alone. Settings → the `qwen` provider → **Connect console**:

1. saves the console profile/site/region,
2. launches `bl auth login --console --console-site <site> [--config <profile>]` in the terminal,
3. polls `bl auth status --output json` until the login is observed,
4. reads back the **workspace principal** (`ws-…` from the API key's base-URL host, else the masked console token) as the verified identity,
5. refreshes the row.

The identity is a real read-back, never a typed email: `bl` exposes no email, so the account-scoped workspace id is the honest principal. A mismatch against a previously verified principal fails closed.

### The permanent fix for the recurring browser login

The console token is a **browser session token**; `bl` can renew it itself (`refreshAccessToken` → `POST /modelstudio/cli/generateAccessToken`) **only when an Alibaba Cloud OpenAPI AK/SK is configured**. Without it, every expiry means a manual browser login. The settings pane therefore surfaces the one-time gesture:

- Create an AccessKey: <https://ram.console.aliyun.com/manage/ak>
- `bl auth login --open-api --access-key-id … --access-key-secret …`

After that, the CLI renews its own console session indefinitely.

## Failure modes

| Symptom | Cause | Handling |
|---|---|---|
| Row present, no quota windows + `stale` | Console session dead | Row shows the `sessionExpired` hint; **Connect console** re-authenticates |
| Browser login keeps returning | No OpenAPI AK/SK | Configure AK/SK once (link above) → CLI self-renews |
