# 1.0 (9) 반려 답장 (App Store Connect › 앱 심사 메시지)

빌드 1.0 (20)을 심사에 다시 제출하면서 아래 글을 답장으로 보낸다.
실제 기기에서 녹화한 ATT 영상을 첨부할 때만, Guideline 2.1 문단 끝에 다음 문장을 덧붙인다: "The attached screen recording, captured on a physical iPhone, shows a fresh install, the ATT prompt appearing before any tracking data is collected, and the flow after it."
답장은 App Store Connect 웹의 앱 심사 화면에서만 보낼 수 있다(App Store Connect API에는 심사 메시지 기능이 없다). 같은 내용은 심사 메모(`fastlane/metadata/review_information/notes.txt`)에도 들어 있다.

```
Hello,

Thank you for the review. We have submitted build 1.0 (20) with these changes.

Guideline 4 - Design
The onboarding screens now fit the iPhone app window on iPad without cutting off any text or controls. We checked every onboarding step on iPad Air 11-inch.

Guideline 5.1.1(iv) - Permission requests
The button on the screen before the photo library request now says "Continue". After the system prompt, onboarding continues whatever the user chooses, and the app no longer asks users to reconsider. If photo access is off, the Manual and Gallery tabs only state that photos can't be shown without access, with a link to Settings.

Guidelines 5.1.1(i) and 5.1.2(i) - Third-party AI
Fewshot does not send any user data to a third-party AI service. Auto-sorting uses Google's open EmbeddingGemma 2 model, which the app downloads once as a file from Hugging Face (huggingface.co) and runs entirely on the device. Photos, videos, and the data computed from them never leave the device. The only network requests are this model file download, which contains no user data, and Google AdMob ads in the free version. The model download screen in onboarding and our privacy policy (https://goyo-drive.github.io/fewshot/privacy/) state this, and we added it to the App Review Information notes.

Guideline 5.2.5 - Apple trademarks
We removed "iPhone" from the subtitle in every localization (Japanese, Thai, Vietnamese, Simplified Chinese, and Traditional Chinese).

Guideline 2.1 - App Tracking Transparency
The ATT prompt now appears right after the first-run tutorial ends (Done or Skip), whether or not photo access is granted. Before, it appeared only after the user sorted three photos, which is not possible without photo access. The Google Mobile Ads SDK starts only after the ATT prompt has been answered. To see it, install the app fresh, go through the first-run tutorial, and tap Done or Skip.

Other changes in this build
The free plan changed since the last review. The AI's picks now go straight into their classes, and the Auto tab shows them one at a time so the user can confirm or fix each one. The free plan sorts up to 30 photos a day, and users can choose to watch a rewarded ad (Google AdMob) in the Auto tab to sort 30 more each time. The two sorting tabs are now named Manual and Auto. The ad plays only when the user taps the button. The description, screenshots, and App Review notes are updated to match.

Best regards
```
