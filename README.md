# StockSage Research

StockSage is a native SwiftUI workspace for keeping a watchlist, recording paper trades and examining the evidence behind market research. The macOS app includes a journal, CSV import, portfolio and risk views, and separate research screens for different time horizons.

A fresh install starts with web access off. No credentials, market feeds, model weights, account records or precomputed results ship with the source. The app uses a separate bundle identifier, local storage and Keychain service names. It does not import data from another installation.

[Walk through a drawdown by hand](docs/DRAWDOWN.md). In one sample, four observations sit below the peak. The longest run lasts three. Follow the same calculation from the Swift test to the app's backtest code.

## Check drawdown offline

For `[100, 80, 90, 120]`, the [drawdown calculation](StockSage/Sources/StockSage/StockSageDrawdown.swift) returns `[0%, -20%, -10%, 0%]`. The series stays below its peak for two observations. Returning to the previous peak also ends a run, even without a new high.

Run the [sample cases](tools/CheckDrawdown.swift) from the repository root with Swift 6. The check compiles only the calculation and the cases. It needs no market data or app build.

```sh
tools/check-drawdown.sh
```

Expect ten `PASS` lines. The [Swift Testing suite](StockSageTests/StockSageDrawdownTests.swift) also checks depth and duration in Xcode.

## Run on macOS

Use an Apple silicon Mac running macOS 26.5 or later. Choose Xcode with Swift 6 and the macOS 26.5 SDK or newer. Open `StockSage.xcodeproj`, choose the `StockSage` scheme and select **My Mac**. For local use, select **Sign to Run Locally** if Xcode requests a signing identity.

To explore without a provider, add a symbol to Watchlist. In **Library → Holdings & journal → Journal**, enter a fictional trade and inspect its details. You can also import a CSV or restore a backup you select. A watchlist symbol alone does not fetch prices when web access is off.

## Check the code

From the repository root, run the compile check and the native macOS tests with the following commands.

```sh
tools/gate.sh . tests
tools/runtests.sh .
```

The first command compiles the macOS module and typechecks tests. The second builds the app with a local signing identity and runs Swift Testing serially. The test host disables startup services and uses synthetic fixtures. The Xcode test navigator can also run individual suites, including `StockSageResearchAccessTests`, `StockSageJournalCSVImportTests` and `ToolPolicyTests`.

The source includes the existing iOS and widget targets. Verification for this export covers macOS. There is no provisioning profile or release configuration for a distribution account.

## Optional integrations

- **Web access** in Settings permits external requests. **Offline Mode** overrides it. Some views require separate data-provider access and remain empty without it. Use only services and data you have permission to access.
- The market-data adapter can read a key saved in Settings or the app-specific `STOCKSAGE_RESEARCH_MASSIVE_API_KEY` environment variable. The filings adapter requires a contact email in Settings before sending native requests. The address is included in the provider request header.
- Model services are off unless you set `STOCKSAGE_RESEARCH_ENABLE_MODELS` to `1` for the app process. Configure a compatible local server separately. Remote endpoints also require web access. No external command runner is configured.
- Notification and messaging features need their own settings. Keep keys and chat identifiers outside the repository. A configured external service can receive requests or research text when you use it.

The public source excludes private deployment scripts, account migration, live diagnostics and historical run data. Research output does not authorize an order or establish a profitable strategy.

## Source credit

The headline sentiment prompt in [StockSageLocalSentiment.swift](StockSage/Sources/StockSage/StockSageLocalSentiment.swift) adapts FinGPT material. The source reference, copyright and MIT license are retained with the prompt. [generate_alert_sounds.py](tools/generate_alert_sounds.py) recreates the notification sounds from synthesized tones.
