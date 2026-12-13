# Privacy Policy for BolKey

**Effective Date:** December 2026  
**License:** MIT Open Source

## Summary

**BolKey does not collect, store, transmit, or sell any personal data, voice audio, or typed text.**

Everything happens locally on your device.

## Audio & Keyboard Input

- **Microphone Audio:** Processed strictly on your device in temporary memory by local ONNX speech-to-text models (`sherpa-onnx`). Audio is never saved to disk permanently and never uploaded to any server.
- **Typed & Dictated Text:** Stays exclusively inside the app you are typing into. On iOS, when you tap the microphone on the BolKey keyboard, the dictated snippet is temporarily passed between the BolKey app and BolKey Keyboard via the local on-device App Group container (and clipboard fallback) solely to insert text at your cursor.
- **Allow Full Access (iOS):** Requested only so the BolKey Keyboard extension can hand off dictation to the local BolKey app via `bolkey://dictate` and read the local result. BolKey never logs keystrokes and never sends typed text over the network.

## Network Requests

BolKey operates **zero backend servers**, **zero accounts**, **zero analytics**, **zero crash trackers**, and **zero advertising SDKs**.

The only network requests BolKey ever makes are **user-initiated, one-time downloads of open-weight speech recognition model files** (`.onnx` and `tokens.txt`) directly from [Hugging Face](https://huggingface.co/parismitaglobalsolutions/indicconformer-sherpa-onnx). Once downloaded, BolKey works completely offline in Airplane Mode.

## Children's Privacy

BolKey does not knowingly collect any personal information from anyone, including children under 13.

## Open Source Verification

BolKey is open source under the MIT License. Anyone can inspect the full source code to verify these privacy guarantees.

## Contact

For privacy questions or support, please open an issue on the BolKey GitHub repository or contact the developer listed on the App Store / Google Play store page.
