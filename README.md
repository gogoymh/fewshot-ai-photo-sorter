# Fewshot: AI Photo Sorter

<p align="center">
  <img src="Fewshot/Assets.xcassets/AppIcon.appiconset/AppIcon.png" width="160" alt="Fewshot app icon">
</p>

<p align="center">
  <strong>Sort a few photos. The AI on your iPhone sorts the rest.</strong><br>
  Your photos stay on the phone.
</p>

<p align="center">
  <a href="https://apps.apple.com/app/fewshot-ai-photo-sorter/id6824167683"><strong>App Store</strong></a>
  &nbsp;·&nbsp;
  <a href="https://goyo-drive.github.io/fewshot/">Website</a>
  &nbsp;·&nbsp;
  <a href="https://goyo-drive.github.io/fewshot/support/">Support</a>
  &nbsp;·&nbsp;
  <a href="https://goyo-drive.github.io/fewshot/privacy/">Privacy</a>
</p>

<p align="center">
  iOS 17 &nbsp;·&nbsp; SwiftUI &nbsp;·&nbsp; SwiftData &nbsp;·&nbsp; On-device
</p>

Fewshot files an iPhone photo library into classes you name. You sort a handful of photos yourself. From those examples the app learns what each class looks like and files the rest.

The name is the method. A few labeled photos are enough to sort a library, and the sorting runs on the phone.

## Contents

- [Features](#features)
- [How it works](#how-it-works)
- [The app](#the-app)
- [Plans](#plans)
- [Getting started](#getting-started)
- [Repository](#repository)
- [Privacy](#privacy)
- [Testing](#testing)
- [Release](#release)

## Features

- **Manual.** One photo at a time. Tap a class to file it and move on. Swipe up to skip. Undo the last card, or jump to a date.
- **Auto.** After each class has enough samples, Fewshot files the photos it is sure about. On the Auto tab, swipe up to accept a prediction, or tap another class to fix it. What you sort, accept, or fix is what it learns from next.
- **Camera.** Pick a class and shoot with the system camera. The photo or video lands in the library already in that class, and the camera stays open for the next shot.
- **Gallery.** Browse everything, the photos you sorted, one class, photos waiting for review, or the ones you skipped. Pinch to show 1 to 7 photos across. Open a photo, change its class, select a set, or share it.
- **Photos albums.** Each class can keep a matching album in the Photos app. The original photo stays where it is.
- **On-device model.** EmbeddingGemma 2 runs locally through LiteRT. The model is about 388 MB and downloads once.

## How it works

Auto-sorting starts when at least two classes each have enough labeled photos. The default is 5 per class. In Settings you can choose any number from 3 to 20.

Fewshot uses Google's EmbeddingGemma 2 model. It runs on the iPhone through LiteRT and turns each photo into a vector. A new photo is compared with the photos you already sorted.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/how-it-works-dark.png">
    <img src="docs/how-it-works.png" width="900" alt="Photos you sort and a new photo pass through Google EmbeddingGemma 2 on the iPhone. Each class is scored by the mean cosine of its 5 nearest samples, then a softmax at temperature 0.05. The photo is filed when confidence meets the strictness you set, and stays on Manual under that line.">
  </picture>
</p>

1. The model turns a photo into an embedding. A video contributes up to 4 frames, spaced across the clip, as one input. The long side of an image is capped at 768 pixels.
2. Each class is scored by the mean cosine similarity of its 5 nearest samples. A fixed number of neighbors keeps a class with a larger sample set from winning on size alone. The classifier keeps the 300 most recent samples of each class.
3. The scores pass through a temperature softmax (temperature 0.05). That confidence is compared with the strictness you picked.

| Strictness | Confidence | What you get |
| --- | --- | --- |
| Relaxed | 0.50 | More photos filed on their own |
| Balanced | 0.65 | The default |
| Strict | 0.80 | Only the photos the model is sure about |

A photo under the line stays on the Manual deck for you to sort. A photo over the line is filed at once. An automatic filing is not a training sample, so a wrong one does not teach the next round. Photos you sort yourself, and photos you accept or correct on the Auto tab, are the samples. Every 5 new labels, the waiting predictions are computed again.

On the free plan the model files up to 30 photos a day. The count resets at local midnight, and opening the app the next day continues where it stopped. If you move a photo the model filed into a different class, that photo leaves the day's count. Pro files the whole library and can continue in the background while the iPhone is charging.

The model is the LiteRT build of `google/embeddinggemma-2` (text and vision, 440M, int4). The file is `embeddinggemma-2-text-vision-440m.litertlm`, from [litert-community/embeddinggemma-2-text-vision-440m-litert-lm](https://huggingface.co/litert-community/embeddinggemma-2-text-vision-440m-litert-lm).

## The app

| Tab | What you do there |
| --- | --- |
| Manual | Sort photos yourself. Tap a class, swipe up to skip, undo, or jump to a date. The sorted count opens the photos you can still fix. |
| Auto | Photos the model has already filed, with its class marked. Swipe up to accept that class. Tap another class to change it. |
| Camera | Choose a class and shoot. New photos and videos are saved already sorted. |
| Gallery | Filter, select, reclassify, send photos back to Manual, or share them. |
| Settings | Replay the tutorial, edit classes, set the sample count and strictness, download or remove the model, sync albums, and manage Pro. |

The first launch walks through the real screens in seven steps. When that tutorial finishes, or when you skip it, the app asks for ad consent and tracking permission. Photo access is a separate prompt. If you decline it, Manual and Gallery say the library cannot be shown and link to Settings.

The interface is black and white: ink on paper, light or dark. Progress and confidence are drawn as a ruler. Those tokens live in `Fewshot/Shared/Theme.swift`.

Strings for the interface are in `Fewshot/Localizable.xcstrings` and `Fewshot/InfoPlist.xcstrings`. App Store copy for each locale is under `fastlane/metadata/`.

## Plans

| | Free | Pro |
| --- | --- | --- |
| Classes | 4 classes | No class limit |
| Auto-sorting | 30 photos a day, continued the next day | The whole library, including in the background while charging |
| Ads | A native ad card every 12 photos. When an ad is not available, that slot offers Pro. | No ads |
| More sorts today | On the Auto tab, watch an ad to sort 30 more photos. You can do this as many times as you want that day. | No daily cap |

Pro is a monthly subscription, a yearly subscription with a 7-day free trial, or a one-time lifetime purchase. The StoreKit file in this repo prices the Korean storefront at ₩2,900 a month, ₩19,000 a year, and ₩39,000 for the lifetime purchase. The price on the App Store is the one set in App Store Connect.

Product IDs use the bundle ID `com.minhyeong.albumate` as a prefix:

- `com.minhyeong.albumate.pro.monthly`
- `com.minhyeong.albumate.pro.yearly`
- `com.minhyeong.albumate.pro.lifetime`

Sorting does not add a server cost, because the model runs on the device. The lifetime purchase sits next to the two subscriptions for that reason.

Subscriptions renew until canceled at least 24 hours before the period ends. Payment is charged to the Apple account. Terms of use are Apple's standard EULA.

## Getting started

The project was last upgraded with Xcode 26. The deployment target is iOS 17.

1. Open `Fewshot.xcodeproj` and run the **Fewshot** scheme. Swift Package Manager fetches [Google Mobile Ads](https://github.com/googleads/swift-package-manager-google-mobile-ads), the [User Messaging Platform](https://github.com/googleads/swift-package-manager-google-user-messaging-platform), and [LiteRT-LM](https://github.com/google-ai-edge/LiteRT-LM).
2. Purchases in a local run use `Config/Fewshot.storekit`.
3. The app name, bundle ID, and AdMob IDs live in `Config/App.xcconfig`. Debug builds use Google's test ad units. Release builds use the production IDs in that file.

The model file is not in the repo. The app downloads it on first use, after telling you the size.

## Repository

```
Fewshot/            App source: screens, classifier, photo library, ads, purchases
FewshotTests/       Classifier, free-plan, and on-device model tests
FewshotUITests/     First-launch walkthrough
Config/             Name, bundle ID, ad units, StoreKit products
fastlane/metadata/  App Store copy
release/            Privacy notes, purchase setup, and the public site
scripts/            Metadata checks, screenshots, archive, and upload
```

## Privacy

Embeddings are computed on the phone. Fewshot does not upload a photo to sort it. The network uses are the one-time model download, App Store purchases, and Google ads, including the consent and tracking prompts.

- Privacy policy: https://goyo-drive.github.io/fewshot/privacy/
- Support: https://goyo-drive.github.io/fewshot/support/
- Subscription terms: https://www.apple.com/legal/internet-services/itunes/dev/stdeula/

## Testing

```bash
xcodebuild test -scheme Fewshot -destination 'platform=iOS Simulator,name=iPhone 17 Pro'
```

The on-device accuracy test needs the model file and a folder of sample photos, one directory per class:

```bash
TEST_RUNNER_FEWSHOT_MODEL_PATH=/path/embeddinggemma-2-text-vision-440m.litertlm \
TEST_RUNNER_FEWSHOT_SAMPLES_DIR=/path/samples \
xcodebuild test -scheme Fewshot -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  -only-testing:FewshotTests/EmbeddingIntegrationTests
```

## Release

The public site is https://goyo-drive.github.io/fewshot/. Publish it with `scripts/publish_site.sh`.

Archive and the other preflight checks:

```bash
scripts/release_preflight.sh --archive
```

Store listing, screenshots, and the App Store upload steps are in [release/README.md](release/README.md). That checklist is written in Korean.

## Credits

This app was made as part of the Pseudo Lab No-More-Slops group.

Copyright 2026 Minhyeong Yu. [12ymh12@gmail.com](mailto:12ymh12@gmail.com)

---

Made by [Goyo Drive](https://goyodrive.com/).

<!-- yuniverse:start -->
<p align="center">
  <a href="https://github.com/gogoymh/yuniverse"><img src="https://raw.githubusercontent.com/gogoymh/yuniverse/main/assets/yuniverse-banner.svg" alt="Part of Yuniverse" width="100%"></a>
</p>
<!-- yuniverse:end -->
