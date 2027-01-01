# Connect for this session

Each launch starts offline. **Connections** (Command-K) can show **Reconnect** with your last connection type. The API form remembers your provider and model. Review the settings and approve the connection again. Choose **Sample** and **Try it free with sample data** to clear the reconnect prompt. Switching models clears the conversation, stops any listening or playback and preserves your saved role. Standard voice stays selected; Enhanced voice turns off. Switching to Sample mode leaves saved credentials in Keychain. Opening Connections cancels pending work. A provider may charge for work already received.

- **Subscription · ChatGPT** sends approved requests to OpenAI. Read **Privacy…**, review the sharing notice and allow the requests you start. ChatGPT sign-in is included in the free app. Sign-in requests profile and email access. If provided, your email labels the saved account. AxisZero does not launch Codex or import its credentials. Choose **Continue with ChatGPT** or **Use saved sign-in**. [Eligibility and plan limits](https://developers.openai.com/siwc/quickstart) apply. **Manage usage** opens [ChatGPT settings](https://chatgpt.com/settings/usage). **Disconnect ChatGPT** clears active local tokens and requests revocation.
- **Subscription · Claude** uses the [official Claude Code command-line app](https://code.claude.com/docs/en/quickstart) installed separately on this Mac. Open Terminal, run `claude` and sign in there with an eligible Claude subscription. Back in AxisZero, select **Claude** and choose **Check Claude Code**. Look for **Claude subscription detected**. If you see **Other Claude Code sign-in**, check the billing method in Claude Code before continuing. API and cloud accounts can incur separate charges. Review the recipient, allow the requests you start and choose **Use Claude Code**. Your plan limits and extra usage settings still apply.
- **API key** offers editable model IDs for OpenAI, Anthropic (Claude) and xAI (Grok). For Claude, use your Anthropic API key and a model ID available to your account. Verify the destination, enter your key, select **Trust this provider** and choose **Check key**. Select **Custom endpoint** for another compatible service. See [Custom APIs](#custom-apis) below. API usage can incur charges separately from subscriptions.
- **AxisZero Voice** has its own choices. See [AxisZero Voice](voice.md).

In live mode, **Ask** sends your text and up to three recent exchanges to the selected provider. Recognized local commands are handled on this Mac after transcription. Keep private details out. The app doesn’t add your workspace or assistant names. “Plan my morning” opens the local preview after a successful reply. You can also choose **Preview Daily Planner** directly. Choose **Try sample**, review the result, then confirm or decline. The model cannot approve a hire.

After hiring, type tasks and time constraints, then choose **Draft plan**. The selected model receives the current field and the preferred focus length if a pack is installed. The fictional schedule stays local. The app does not automatically retry with another provider or billing method. Provider retention policies still apply.

## Troubleshooting Claude Code

AxisZero looks for Anthropic’s signed native executable at `~/.local/bin/claude`, `/opt/homebrew/bin/claude` or `/usr/local/bin/claude`. If the check fails, update Claude Code, run `claude auth status` in Terminal and check the account shown. Apps launched from Finder can have different settings from your shell. If your sign-in changes, open **Connections** and check it again before sending. AxisZero requests Sonnet with tools off and does not automatically switch to a saved API key.

## Custom APIs

1. Choose **API key**, then **Custom endpoint**. Match the format to your provider’s documentation.
2. Enter a trusted HTTPS base URL including its version path, such as `https://models.example/v1`, or paste the full matching endpoint. Enter the exact model ID. Wait for **Sends to** and review the destination before entering the key. If **Trust this provider** stays disabled, type the URL and model ID directly. Changing the URL clears the unsaved key. Keep secrets out of both fields. The last selected API, URL, format and model are remembered in local preferences.
3. Enter the key in the secure field and grant permission. **Check key** requests model metadata. **Use saved key** reuses the key for this provider or exact custom base URL. **Remove key** deletes that Keychain entry. Existing OpenAI and ElevenLabs entries work unchanged.
4. For a custom service without metadata access, choose **Skip model check**. This saves the key without verification and can replace a previous key. Choose **Ask** with fictional text to test generation. Metadata alone cannot confirm available credit or generation access.

| Format | Request path | Authentication | Expected response |
|---|---|---|---|
| [OpenAI Chat Completions](https://developers.openai.com/api/reference/resources/chat) | `/chat/completions` | Bearer | JSON assistant text with a completed turn |
| [Anthropic Messages](https://platform.claude.com/docs/en/api/messages/create) | `/messages` | x-api-key | JSON text blocks with end_turn |
| [OpenAI Responses](https://developers.openai.com/siwc/token-sharing-open-source/models-and-inference) | `/responses` | Bearer | Completed event stream or completed JSON response. Requests disable storage. |

The app rejects redirects, URL credentials, queries and fragments. A provider that requires another payload, authentication scheme or protocol needs its own integration.

[All guides](README.md) · [Project home](../README.md)
