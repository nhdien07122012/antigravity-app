# 📝 Nhật Ký Thay Đổi (CHANGELOG)

Tất cả các thay đổi đáng chú ý của dự án Antigravity Mobile sẽ được ghi nhận tại đây theo chuẩn kỷ luật phần mềm.

---

## [v1.2.12] - Build 49 - 2026-12-27
- **Commit:** `008692e`
- **GitHub Actions Run:** `52104269368` (runner `macos-26` đang xếp hàng chờ cấp máy ảo trên GitHub Actions; theo dõi hoặc bấm **Re-run jobs** tại Actions để xuất file IPA).
- **Mục tiêu thay đổi tóm tắt:** Sửa triệt để lỗi phần trạng thái dưới email trên tab `Hạn Mức` vẫn hiển thị `"Đang đồng bộ hạn mức..."` sau khi tab `Không Gian` đã đồng bộ xong dữ liệu hạn mức.
- **Chi tiết kỹ thuật các file đã chỉnh sửa:**
  - `ios/App/App/Sources/Core/UsageQuotaService.swift`:
    - Hủy `deferredWorkspaceSyncTask` trong cả `refreshUsage(...)` và `ingestRawPayload(...)` để tác vụ trễ từ tab `Không Gian` không kích hoạt lại `.loading` sau khi đã có snapshot mới.
    - Cập nhật `warmAccountKey = resolvedKey`, `lastSyncAccountKey = resolvedKey`, `lastBackgroundWarmSyncAt = Date()` trong `ingestRawPayload` khi `source == "probe"`, tránh `activeContextDidChange` hủy `probeWebView` hoặc đồng bộ lại khi nhận diện email từ tài khoản đang mở.
    - Kiểm tra độ tươi snapshot (`< 90s` trong `activeContextDidChange` & `onUsageTabSelected`, `< 60s` trong `syncAlongsideWorkspaceIfNeeded`) khi chưa có hội thoại mới hơn để tab `Hạn Mức` hiển thị ngay `"Cập nhật ..."` thay vì bật lại vòng quay `"Đang đồng bộ hạn mức..."`.
    - Khôi phục `syncState` sạch nếu `probeWebView` bị WebKit thu hồi tiến trình (`webViewWebContentProcessDidTerminate`) và hủy `closeModalTimer` cũ khi bắt đầu `__agRunUsageProbe`.
  - `src/version.ts`, `ios/App/App.xcodeproj/project.pbxproj`, `.github/workflows/build-ipa.yml`: Nâng cấp lên `v1.2.12 (Build 49)`.

---

## [v1.2.11] - Build 48 - 2026-12-26
- **Commit:** `89650de` (đổi runner `macos-26`: `e0c8a23`)
- **GitHub Actions Run:** `51944496519` (CI `macos-26` + Xcode `26.6`, iOS SDK `26.5`, status: `completed / success`, IPA `1,856,199` bytes)
- **Mục tiêu thay đổi tóm tắt:** Khôi phục hoàn toàn giao diện Web chuẩn Liquid Glass trước 2 lần thay đổi Remote Native UI (`v1.2.9` & `v1.2.10`) và tối ưu tốc độ toàn diện (`WKWebView` tải lười theo dự án, dùng chung `WKProcessPool` & cache `WKUserScript`, gỡ bỏ toàn bộ script quét DOM/observer của Remote UI, giảm mạnh CPU/RAM của `watcherScriptSource` và `passiveUsageScript`). Giữ nguyên 100% tính năng: 5 Tab Liquid Glass, thông báo hoàn thành dự án, đa tài khoản Google, tải file kiểu Safari, đồng bộ hạn mức song song.
- **Chi tiết kỹ thuật các file đã chỉnh sửa:**
  - `ios/App/App/Sources/Views/WorkspaceTabView.swift`: Khôi phục nguyên bản giao diện Web Liquid Glass của `v1.2.8` (`b274f97`).
  - `ios/App/App/Sources/Views/SettingsTabView.swift`: Gỡ bỏ công tắc `Giao Diện Remote Native`.
  - `ios/App/App/Sources/Core/WorkspaceModelsAndStore.swift`: Gỡ bỏ các kiểu dữ liệu `RemoteConversationItem`, `RemoteConversationSection`, `RemoteFeedSnapshot`, `RemoteFeedFilter`, `RemoteTimeLocalizer`.
  - `ios/App/App/Sources/Core/WorkspaceWebCoordinator.swift`:
    - Gỡ bỏ hoàn toàn `remoteFeedScriptSource`, `ingestRemoteFeedPayload`, và toàn bộ state/method Remote UI (giảm từ `2,844` xuống `1,938` dòng).
    - **Tối ưu khởi động & bộ nhớ:** Tải lười `WKWebView` chỉ cho dự án đang mở trong `loadWorkspaces()` (các dự án khác chỉ tạo khi người dùng chuyển sang trong `switchWorkspace` rồi giữ sống 0ms), dùng chung `sharedProcessPool`, cache `WKUserScript`, bật `suppressesIncrementalRendering = false`, tắt `allowsLinkPreview = false`, đặt `decelerationRate = .normal`.
    - **Tối ưu CPU & reflow:** Gỡ `document.body.style.zoom` kép (chỉ giữ `webView.pageZoom`), đổi `innerText.substring(0, 10)` -> `textContent.slice(0, 10)` trong `didFinish`, bỏ `UserDefaults.standard.synchronize()`, giãn `syncAlongsideWorkspaceIfNeeded` lên `4.0s` sau `didFinish` để không tranh chấp lúc tải trang đầu.
    - **Tối ưu `watcherScriptSource`:** Bỏ hẳn `MutationObserver` và `check()` trên frame wrapper `antigravity.google.*`, loại bỏ `querySelectorAll('*')` khỏi đường nóng, chuyển sang chu kỳ thích ứng (`600ms` khi bận, `1500ms` khi rảnh, `3000ms` khi ẩn), chỉ fallback `innerHTML` tìm email tối đa 1 lần, giãn kiểm tra tài khoản lên `3500ms` (+ gọi ngay khi đổi route).
  - `ios/App/App/Sources/Core/UsageQuotaService.swift`: Tiết lưu `passiveUsageScript` trên WebView chính (`IS_PASSIVE_ONLY`: debounce `700ms`, không chạy `attachShadowObservers()` hay timer `240ms` khi chưa mở hộp thoại) — giữ nguyên tốc độ đồng bộ chủ động trên `probeWebView`.
  - `src/version.ts`, `ios/App/App.xcodeproj/project.pbxproj`, `.github/workflows/build-ipa.yml`: Nâng cấp lên `v1.2.11 (Build 48)`.

---

## [v1.2.10] - Build 47 - 2026-12-26
- **Commit:** `f725bc1` (commit kích hoạt lại CI: `d543bd9`)
- **GitHub Actions Run:** `51919708238` / `51921440107` — chờ tài nguyên runner `macos-15` arm64 (GitHub báo quá tải hàng đợi và tự hủy trước khi cấp máy ảo, chưa phát sinh lỗi code/build; có thể bấm **Re-run jobs** trực tiếp trên Actions để xuất file IPA).
- **Mục tiêu thay đổi tóm tắt:** Khắc phục triệt để 3 lỗi giao diện Remote Native trên Build 46: chặn nhận nhầm logo `A` làm nút quay lại trên màn hình Home, lấy đủ toàn bộ dự án/hội thoại bên dưới màn hình (loại bỏ dòng chú thích mờ `"1 pinned conversation"`), và hợp nhất thanh tiêu đề cuộc trò chuyện thành 1 tầng Liquid Glass duy nhất (ẩn header web trùng lặp + tự ẩn thanh 5 Tab đáy khi đang chat để khung nhập tin nhắn rộng rãi chuẩn iOS).
- **Chi tiết kỹ thuật các file đã chỉnh sửa:**
  - `ios/App/App/Sources/Core/WorkspaceWebCoordinator.swift`:
    - Bổ sung `@Published var activeConversationTitle` (đặt ngay khi mở/tạo hội thoại, đồng bộ tiêu đề live chỉ khi đang ở trong hội thoại, xóa khi về Home/đổi dự án) và phát lệnh `setRemoteMode` đồng bộ xuống mọi `WKWebView` khi bật/tắt `remoteUiEnabled`.
    - Bỏ cơ chế tự động ép `isViewingConversation = true` trong `ingestRemoteFeedPayload` để màn hình Home không bao giờ bị tự lật về giao diện Web cũ.
    - Nâng cấp `remoteFeedScriptSource`: thêm `isOnHomeScreen(hostInfo)`, `hasTopBarSettingsButton()`, `hasHomeSectionHeading()`, `hasExplicitBackButton()` và siết `findBackButtonInTopBar(hostInfo)` để không nhận nhầm logo `A`.
    - Bỏ điều kiện cắt `r.bottom > vh - 95` trong `extractRemoteSections()`, thay bằng nhận diện chính xác `composerContainer` ở đáy và lọc bỏ các dòng chú thích `NOTE_TEXT_RE` (`"1 pinned conversation"`, `"No conversations"`); cải tiến `simulateTap` dùng `scrollIntoView({ block: 'center' })` cho các dòng bên dưới màn hình.
    - Thêm `applyRemoteChatChrome(shouldHideHeader, backBtn)` và `clearRemoteChatChrome()` gắn `<style id="__ag_remote_chat_css__">` ẩn thanh header web trùng lặp trong hội thoại mà vẫn giữ kết nối các nút `data-ag-chat-back`, `data-ag-chat-more`, `data-ag-chat-panel` cho thanh công cụ Native (`toggleChatPanel`, `openChatWebMenu`, `goBackToList`).
  - `ios/App/App/Sources/Views/WorkspaceTabView.swift`:
    - Ẩn thanh 5 Tab đáy khi đang mở hội thoại ở chế độ Remote Native (giữ nguyên đủ 5 Tab ở màn hình Home Remote).
    - Tinh gọn `remoteConversationToolbar` thành 1 tầng Liquid Glass (`<`, tiêu đề hội thoại, nút `sidebar.right` mở Panel, menu `...` có mục `Hội Thoại`: `Menu Hội Thoại Web`, `Tải Lại Hội Thoại`, `Chế Độ Toàn Màn Hình`).
  - `src/version.ts`, `ios/App/App.xcodeproj/project.pbxproj`, `.github/workflows/build-ipa.yml`: Nâng cấp lên `v1.2.10 (Build 47)`.

---

## [v1.2.9] - Build 46 - 2026-12-26
- **Commit:** `e0cf3b4`
- **GitHub Actions Run:** `51918496990` (CI macOS 15 + Xcode 26.3, SDK `26.2`, status: `completed / success`)
- **Mục tiêu thay đổi tóm tắt:** Thiết kế lại tab `Không Gian` theo giao diện **Remote Native SwiftUI Liquid Glass** (Phương án 3: 1 tầng thanh tiêu đề Liquid Glass duy nhất, danh sách thư mục dự án & hội thoại sắc nét chuẩn iOS 26 có Việt hóa thời gian `4g`, `2ngày`, nút nổi `+ Mới trên <Host>` và `Tìm kiếm`, vẫn giữ nguyên thanh 5 Tab đáy thu nhỏ khi cuộn) kèm tùy chọn chuyển đổi qua lại với giao diện Web gốc.
- **Chi tiết kỹ thuật các file đã chỉnh sửa:**
  - `ios/App/App/Sources/Core/WorkspaceModelsAndStore.swift`: Bổ sung `RemoteConversationItem`, `RemoteConversationSection`, `RemoteFeedSnapshot`, `RemoteFeedFilter` và `RemoteTimeLocalizer` (Việt hóa `m/h/d/w/mo/y` -> `ph/g/ngày/tuần/tháng/năm`).
  - `ios/App/App/Sources/Core/WorkspaceWebCoordinator.swift`:
    - Tiêm `remoteFeedUserScript` (`.atDocumentEnd`, `forMainFrameOnly: false`) trích xuất thông tin thiết bị (`hostName`, `isHostOnline`), danh sách mục Đã ghim / Thư mục dự án / Hội thoại và chuyển tiếp lệnh mở hội thoại, tạo mới, quay lại, làm mới, mở Cài đặt web.
    - Quản lý trạng thái `remoteUiEnabled` (UserDefaults `ag_remote_ui_enabled`), `isViewingConversation`, `isOnGoogleAuthPage`, `shouldShowRemoteHome` để màn hình đăng nhập Google và chế độ toàn màn hình luôn hiển thị chuẩn.
  - `ios/App/App/Sources/Views/WorkspaceTabView.swift`: Xây dựng `RemoteWorkspaceHomeView`, `AntigravityArchShape`, toolbar Liquid Glass 1 tầng, bộ lọc + tìm kiếm trực tiếp và cụm nút nổi `LiquidGlassGroup` (`+ Mới trên <Host>`, `Tìm kiếm`) phía trên thanh 5 Tab đáy.
  - `ios/App/App/Sources/Views/SettingsTabView.swift`: Thêm nút gạt bật/tắt `Giao Diện Remote Native` trong mục Hiển thị.
  - `src/version.ts`, `ios/App/App.xcodeproj/project.pbxproj`, `.github/workflows/build-ipa.yml`: Nâng cấp lên `v1.2.9 (Build 46)`.
- **Lệnh hoàn tác mẫu:**
  ```bash
  git revert e0cf3b4 --no-edit
  ```

---

## [v1.2.8] - Build 45 - 2026-12-21
- **Commit:** `336bc3f`
- **GitHub Actions Run:** `50794826809` (CI macOS 15 + Xcode 26.3, SDK `26.2`, status: `completed / success`)
- **Mục tiêu thay đổi tóm tắt:** Rút ngắn mạnh thời gian đồng bộ hạn mức nhờ cơ chế giữ ấm `probeWebView` song song với tab `Không Gian` (tự động đồng bộ sau khi mở workspace và ngay sau khi kết thúc mỗi cuộc hội thoại, mở tab `Hạn Mức` hiển thị tức thì hoặc chỉ mất `~1–2 giây`), đồng thời Việt hóa triệt để mẫu câu tiếng Anh mới của Google Antigravity (`You have used some of your weekly limit...`, `Five Hour Limit Remaining`).
- **Chi tiết kỹ thuật các file đã chỉnh sửa:**
  - `ios/App/App/Sources/Core/UsageQuotaService.swift`:
    - Giữ ấm `probeWebView` trong bộ nhớ (`isProbePageReady`, `warmAccountKey`), tự đóng modal về Home (`__agCloseUsageModalAfterCapture`) ngay sau khi chụp xong để lần đồng bộ kế tiếp chạy trực tiếp trên SPA sẵn sàng thay vì tải lại toàn bộ trang; tự động fallback sang tải lại đầy đủ sau `7.5s` nếu warm sync không phản hồi và tự dọn khi `webViewWebContentProcessDidTerminate`.
    - Bổ sung `syncAlongsideWorkspaceIfNeeded(...)` và `notifyWorkspaceActivityCompleted(...)` để cập nhật ngầm song song lúc dùng tab `Không Gian`. Nếu tab `Hạn Mức` vừa được đồng bộ dưới `10s` mà không có hội thoại mới, hiển thị ngay ở `0ms`.
    - Rút gọn chu kỳ điều hướng JS (`navTimer` `200ms`, `snapshotWatchTimer` `240ms`, debounce `80ms`), ưu tiên bấm ngay mục đã học (`priority >= 220`) trước khi cuộn, và cập nhật động `LEARNED_LABELS` (`__agBroadcastUpdateLearnedLabels`).
    - Mở rộng `UsageVietnameseLocalizer` dịch trọn vẹn `"You have used some of your weekly/5-hour limit, it will fully refresh in X days, Y hours."` -> `"Giới hạn tuần/5 giờ"` kèm `"Đặt lại sau X ngày Y giờ"`, `"Five Hour Limit Remaining"` -> `"Giới hạn 5 giờ"`.
  - `ios/App/App/Sources/Core/WorkspaceWebCoordinator.swift`: Gọi đồng bộ song song khi hoàn tất tải `Không Gian`, khi kết thúc mỗi cuộc hội thoại (`triggerConversationFinishedNotification`) và khi quay lại app (`>= 15s`).
  - `ios/App/App/Sources/Views/UsageTabView.swift`: Giữ 1 dòng gọn `"Đang đồng bộ hạn mức..."`, dùng warm refresh cho `Làm Mới` / `Thử Lại` và thêm tùy chọn `"Tải Lại Đầy Đủ Từ Web"` trong menu `...`.
  - `src/version.ts`, `ios/App/App.xcodeproj/project.pbxproj`, `.github/workflows/build-ipa.yml`: Nâng cấp lên `v1.2.8 (Build 45)`.
- **Lệnh hoàn tác mẫu:**
  ```bash
  git revert 336bc3f --no-edit
  ```

---

## [v1.2.7] - Build 44 - 2026-12-14
- **Commit:** `efb2a8f`
- **GitHub Actions Run:** `49206870245` (CI macOS 15 + Xcode 26.3, SDK `26.2`, status: `completed / success`)
- **Mục tiêu thay đổi tóm tắt:** Khắc phục triệt để lỗi hộp thoại popup `"Enable Notifications / Download this site as an app... Got it"` của web Antigravity chặn vòng lặp điều hướng ở trạng thái `esc-sub`, khiến cả đồng bộ ẩn lẫn "Xem & Đồng Bộ Trực Tiếp Trên Web" không mở được Settings -> Usage.
- **Chi tiết kỹ thuật các file đã chỉnh sửa:**
  - `ios/App/App/Sources/Core/UsageQuotaService.swift`:
    - Bổ sung `findInterstitialDismissButton(dlg)` nhận diện và tự động bấm nút `"Got it"` / `"Dismiss"` / `"OK"` / `"Đã hiểu"` để đóng ngay các hộp thoại thông báo che màn hình (`Enable Notifications / Download this site as an app`) trước khi bấm `mobile-open-settings`.
    - Giới hạn chặt `probeTick()` trên frame chính `antigravity.google` (`!usercontent`) để không đụng vòng lặp `esc-sub` vào wrapper ngoài trước khi iframe tải xong, và siết bộ lọc `getOpenDialogs()` fallback chỉ nhận panel thực sự chứa nội dung hộp thoại.
    - Giới hạn `escSubCount < 2` để không lặp `Escape` vô hạn nếu gặp popup lạ.
  - `src/version.ts`, `ios/App/App.xcodeproj/project.pbxproj`, `.github/workflows/build-ipa.yml`: Nâng cấp lên `v1.2.7 (Build 44)`.
- **Lệnh hoàn tác mẫu:**
  ```bash
  git revert efb2a8f --no-edit
  ```

---

## [v1.2.6] - Build 43 - 2026-12-14
- **Commit:** `b989749`
- **GitHub Actions Run:** `49205741234` (CI macOS 15 + Xcode 26.3, SDK `26.2`, status: `completed / success`)
- **Mục tiêu thay đổi tóm tắt:** Khắc phục tình trạng cả đồng bộ ẩn và "Xem & Đồng Bộ Trực Tiếp Trên Web" không tự động điều hướng/bắt dữ liệu khi giao diện web Antigravity dùng slide-drawer CSS hoặc Shadow DOM và model mới (`Gemini 4`, `Claude Opus 5.5`), buộc người dùng phải mở web gốc bấm thủ công.
- **Chi tiết kỹ thuật các file đã chỉnh sửa:**
  - `ios/App/App/Sources/Core/UsageQuotaService.swift`:
    - Tách vòng lặp giám sát chụp snapshot (`snapshotWatchTimer` 450ms + `MutationObserver` đệ quy vào mọi `shadowRoot`) độc lập với vòng điều hướng `navTimer`, đảm bảo ngay cả khi người dùng mở "Xem & Đồng Bộ Trực Tiếp Trên Web" (`isInteractive: true`) và tự chạm, hệ thống vẫn tự bắt quota & tự đóng sheet ngay lập tức mà không cần bấm nút `Đọc Ngay`.
    - Bổ sung kiểm tra ranh giới viewport ngang + `aria-hidden`/`inert` vào `isElementRendered`, và lọc text hiển thị thật trong `isRootSettingsMenu` để nhận diện chính xác khi menu `Settings` trượt khỏi màn hình (`translateX(-100%)`) sang trang con (`Models`, tài khoản, `Usage`).
    - Khắc phục lỗi rơi luồng sớm sang `usageProbeFailed` khi duyệt `Settings`, mở rộng giới hạn chiều cao hàng (`<= 220px`) cho thẻ tài khoản, tăng thời gian chờ API ở trang con (`2.4s–4.2s`), dùng `ev.composedPath()` trên cả `pointerdown` và `click` để tự học chính xác nhãn thao tác.
    - Nâng cấp `UsageVietnameseLocalizer.localizeMetricLabel` định dạng gọn tự nhiên tên model kèm chu kỳ giới hạn (VD: `Gemini 4 Carbon Medium (Giới hạn tuần)`, `Gemini 4 Hydrogen Extra High (Giới hạn 5 giờ)`) và chuẩn hóa lại các chuỗi cũ đã lưu trong cache.
  - `src/version.ts`, `ios/App/App.xcodeproj/project.pbxproj`, `.github/workflows/build-ipa.yml`: Nâng cấp lên `v1.2.6 (Build 43)`.
- **Lệnh hoàn tác mẫu:**
  ```bash
  git revert b989749 --no-edit
  ```

---

## [v1.2.5] - Build 42 - 2026-12-14
- **Commit:** `fe30395`
- **GitHub Actions Run:** `49196573177` (CI macOS 15 + Xcode 26.3, SDK `26.2`, status: `completed / success`)
- **Mục tiêu thay đổi tóm tắt:** Sửa cơ chế đồng bộ tab `Hạn Mức` để mỗi lần bấm vào tab `Hạn Mức` sẽ chạy công cụ "Xem & Đồng Bộ Trực Tiếp Trên Web" ở chế độ ẩn hoàn toàn, tự động cập nhật giao diện ngay khi tải thành công, đồng thời Việt hóa toàn bộ nội dung hiển thị hạn mức khi giao diện web Antigravity dùng tiếng Anh.
- **Chi tiết kỹ thuật các file đã chỉnh sửa:**
  - `ios/App/App/Sources/Core/UsageQuotaService.swift`:
    - Cập nhật `onUsageTabSelected(...)` kích hoạt đồng bộ web ẩn mỗi khi chuyển vào tab `Hạn Mức` (bỏ qua ngưỡng trễ 45 giây cũ, chỉ gom trùng lặp `.onChange` + `.onAppear` trong `1.8s` và không ghi đè ngay sau sheet thủ công).
    - Nâng cấp vòng đời đồng bộ nền (`recreateProbeWebView()` / `teardownProbeWebView()`, truyền `reset=false` trong `didFinish` như `InteractiveUsageWebViewController` để không ngắt probe iframe giữa chừng, ghi nhận `usageAccountContext` từ frame chính, và tự dọn WebView ẩn ngay khi lấy dữ liệu xong).
    - Nâng cấp bộ khám phá DOM trong `Settings` (`findInteractiveRow`, phân biệt `isRootSettingsMenu`, duyệt tuần tự các mục con kể cả dòng tài khoản/gói cước kiểu `div` React và tự bấm quay lại `<` nếu vào nhầm mục con, ghi nhớ `explorerTrail` vào `learnedMenuLabels`).
    - Bổ sung `UsageVietnameseLocalizer` tự động dịch sang tiếng Việt cho tên nhóm mô hình (`Các Mô Hình Gemini`, `Các Mô Hình Claude & GPT`), tên giới hạn (`Giới hạn tuần`, `Giới hạn 5 giờ`), thời gian đặt lại (`Đặt lại sau X ngày Y giờ`), thông tin gói (`Hạn mức cao hơn trên...`, `Nâng cấp lên...`, `Gói Miễn Phí`) trên cả snapshot mới và cache đã lưu.
  - `ios/App/App/Sources/Views/UsageTabView.swift` & `LiquidGlassRootView.swift`: Truyền sự kiện `.tabSwitch`, Việt hóa `"Còn X%"` thay cho `"X% left"` và đồng bộ thông báo trạng thái đang tải ẩn.
  - `src/version.ts`, `ios/App/App.xcodeproj/project.pbxproj`, `.github/workflows/build-ipa.yml`: Nâng cấp lên `v1.2.5 (Build 42)`.
- **Lệnh hoàn tác mẫu:**
  ```bash
  git revert fe30395 --no-edit
  ```

---

## [v1.2.4] - Build 41 - 2026-12-12
- **Commit:** `d58ee9c`
- **GitHub Actions Run:** `48999596508` (CI macOS 15 + Xcode 26.3, SDK `26.2`, status: `completed / success`)
- **Mục tiêu thay đổi tóm tắt:** Khắc phục triệt để hệ thống thông báo hoàn thành hội thoại trên iOS (bao gồm cả thông báo trình duyệt `window.Notification` / `ServiceWorkerRegistration.showNotification` khi thu nhỏ app/khóa màn hình): nạp bridge Notification ngay từ `.atDocumentStart` trên tất cả khung (`forMainFrameOnly: false` xuyên vào iframe `antigravity.static.usercontent.goog`), bật theo dõi DOM xuyên Shadow DOM đa khung, tích hợp `BGAppRefreshTask` (`UIBackgroundModes: fetch`) và giữ nguyên phiên không reload xóa trạng thái khi quay lại app từ đa nhiệm.
- **Chi tiết kỹ thuật các file đã chỉnh sửa:**
  - `ios/App/App/Sources/Core/WorkspaceWebCoordinator.swift`:
    - Thêm `earlyNotificationScript` tại `.atDocumentStart` (`forMainFrameOnly: false`) để Antigravity nhận diện `Notification.permission === 'granted'` từ lúc khởi tạo ở mọi iframe và chuyển tiếp trực tiếp `new Notification(...)` lẫn `ServiceWorkerRegistration.prototype.showNotification` sang `UNUserNotificationCenter` (`webNotification`, không bị khóa bởi bộ đếm ổn định 5s lúc mở app).
    - Chuyển `watcherUserScript` sang `forMainFrameOnly: false` kèm `collectDeep` xuyên Shadow DOM, phát hiện trạng thái `conversationBusyChanged`, rút gọn ngưỡng xác nhận hoàn thành nền (`IDLE_CONFIRM_MS = 1800ms`) và phát sóng `__agBroadcastWatcherCommand` xuống các iframe.
    - Nâng cấp vòng đời nền: quét chủ động mỗi 2s trong cửa sổ `beginBackgroundTask`, đăng ký/xử lý `BGAppRefreshTask` (`com.antigravity.mobile.refresh`), tránh reload xóa trạng thái hội thoại vừa xong khi có tab đang chạy ngầm trong `handleAppWillEnterForeground`, và điều hướng đúng tab dự án khi chạm thông báo (`userInfo["workspaceId"]`).
  - `ios/App/App/Info.plist` & `ios/App/App/AppDelegate.swift`: Khai báo `UIBackgroundModes: ["fetch"]` + `BGTaskSchedulerPermittedIdentifiers` và đăng ký `BGTaskScheduler` + mở đúng workspace khi chạm thông báo.
  - `ios/App/App/Sources/Views/SettingsTabView.swift`: Hiển thị trạng thái quyền thông báo hệ thống iOS thực tế (kèm nút mở nhanh Cài đặt iPhone nếu bị tắt) và ghi chú cơ chế chạy nền iOS.
  - `src/version.ts`, `ios/App/App.xcodeproj/project.pbxproj`, `.github/workflows/build-ipa.yml`: Nâng cấp lên `v1.2.4 (Build 41)`.
- **Lệnh hoàn tác mẫu:**
  ```bash
  git revert d58ee9c --no-edit
  ```

---

## [v1.2.3] - Build 40 - 2026-12-09
- **Commit:** `0de8971`
- **GitHub Actions Run:** `#48317990013` (success — Xcode 26.3 / `iphoneos26.2` SDK, `MinimumOSVersion = 18.0`)
- **Mục tiêu thay đổi tóm tắt:** Khắc phục triệt để bước điều hướng bên trong bảng `Settings` của Antigravity (`antigravity.static.usercontent.goog/web/2.39.0/`): tự động cuộn hộp thoại `Settings`, mở rộng nhận diện từ khóa & khám phá tuần tự các mục con (`Usage` ẩn dưới màn hình, `Models`, tài khoản/gói dịch vụ ở cuối danh sách `Settings`) kèm tự học đường dẫn từ `Mở Usage Gốc` và ưu tiên hiển thị dữ liệu hạn mức đã lưu ở đầu màn hình.
- **Chi tiết kỹ thuật các file đã chỉnh sửa:**
  - `ios/App/App/Sources/Core/UsageQuotaService.swift`:
    - Bổ sung cơ chế tự cuộn vùng cuộn bên trong `Settings` (`scrollDialogContainers`) và tự khám phá các mục con (`findSubmenuCandidatesInDialog` cho `Models`, hồ sơ/tài khoản Google AI, cùng nút quay lại `<` `findDialogBackButton`) khi nút `mobile-open-settings` vừa được bấm mở ra.
    - Mở rộng `findUsageButtonElement()` tìm bất kỳ cụm từ chứa `usage`/`quota`/`hạn mức` hoặc nhãn đã tự học (`ag_usage_learned_labels_v1`) từ chuỗi click `clickTrail` khi người dùng từng mở thành công trong `Mở Usage Gốc`.
    - Khử trùng lặp dòng chẩn đoán (`collectedFrameDiags`) và tăng giới hạn text chẩn đoán hộp thoại lên 480 ký tự.
  - `ios/App/App/Sources/Views/UsageTabView.swift`: Đưa `quotaGroupsSection` lên ngay dưới `accountHeaderCard` (phía trên banner cảnh báo nếu đã có snapshot cache) để người dùng luôn xem được số liệu mới nhất ngay khi chạm tab.
  - `src/version.ts`, `ios/App/App.xcodeproj/project.pbxproj`, `.github/workflows/build-ipa.yml`: Nâng cấp lên `v1.2.3 (Build 40)`.
- **Lệnh hoàn tác mẫu:**
  ```bash
  git revert 0de8971 --no-edit
  ```

---

## [v1.2.2] - Build 39 - 2026-12-09
- **Commit:** `1581088`
- **GitHub Actions Run:** `#48310672199` (success — Xcode 26.3 / `iphoneos26.2` SDK, `MinimumOSVersion = 18.0`)
- **Mục tiêu thay đổi tóm tắt:** Khắc phục triệt để tình trạng `probeWebView` chỉ dừng ở vỏ HTML `"Skip to main content feedback"` (`btns=[]`): thêm cơ chế chống đóng băng hiển thị/tiết lưu `requestAnimationFrame` ở thời điểm `.atDocumentStart`, bật quét đa khung (`forMainFrameOnly: false`) xuyên cả `<iframe>` lẫn Shadow DOM trên cả 3 lớp (`probeWebView`, `InteractiveUsageWebViewController`, và tab `Không Gian`), bỏ lớp chắn opaque chặn compositing ở `LiquidGlassRootView`, và thu thập chẩn đoán đầy đủ từ mọi iframe.
- **Chi tiết kỹ thuật các file đã chỉnh sửa:**
  - `ios/App/App/Sources/Core/UsageQuotaService.swift`:
    - Bổ sung `buildEarlyStartJavaScript(spoofVisibility:)` nạp tại `.atDocumentStart` (`forMainFrameOnly: false`): giữ `document.hidden = false`, `document.visibilityState = 'visible'`, `document.hasFocus() = true` và bọc `requestAnimationFrame` + `setTimeout(32ms)` fallback để Google Wiz/React không bị đóng băng trong `WKWebView` nền.
    - Chuyển `buildProbeJavaScript` sang `forMainFrameOnly: false` ở cả `probeWebView` và `InteractiveUsageWebViewController`, bổ sung chui vào `iframe.contentDocument` cùng truyền thông điệp `window.postMessage` tới mọi khung con (`__AG_TRIGGER_USAGE_PROBE__`, `__AG_COLLECT_USAGE_DIAG__`) và chỉ báo `usageLoginRequired` từ khung chính (`isTopFrame`).
    - Mở rộng `collectFrameDiag()` ghi nhận trạng thái `TOP`/`IFRAME`, `visibilityState`, kích thước khung hình và danh sách `iframes`.
  - `ios/App/App/Sources/Core/WorkspaceWebCoordinator.swift`: Đổi `passiveUsageScript` sang `forMainFrameOnly: false`.
  - `ios/App/App/Sources/Views/LiquidGlassRootView.swift`: Giảm lớp chắn nền xuống `.opacity(0.996)` để không bị CoreAnimation pruning đánh dấu che khuất 100%.
  - `src/version.ts`, `ios/App/App.xcodeproj/project.pbxproj`, `.github/workflows/build-ipa.yml`: Nâng lên `v1.2.2 (Build 39)`.
- **Lệnh hoàn tác mẫu:**
  ```bash
  git revert 1581088 --no-edit
  ```

---

## [v1.2.1] - Build 38 - 2026-12-09
- **Commit:** `583f0fe`
- **GitHub Actions Run:** `#48307055359` (success — Xcode 26.3 / `iphoneos26.2` SDK, `MinimumOSVersion = 18.0`)
- **Mục tiêu thay đổi tóm tắt:** Khắc phục triệt để lỗi tự động lấy hạn mức báo hết thời gian chờ (`Chưa tự động mở được bảng Usage`): xuyên Shadow DOM khi dò nút & đọc bảng Usage, loại bỏ nhầm lẫn bấm link logo header gây vòng lặp tải lại, loại bỏ giới hạn độ cao `<span>` & khắc phục độ ưu tiên icon bánh răng SVG 1-path, bỏ `.opacity(0.01)` gây tiết lưu WebKit ở `QuotaProbeHostView`, tự động đóng sheet `Bảng Usage Trực Tiếp` ngay khi đồng bộ xong và bổ sung chi tiết chẩn đoán kỹ thuật.
- **Chi tiết kỹ thuật các file đã chỉnh sửa:**
  - `ios/App/App/Sources/Core/UsageQuotaService.swift`:
    - Bổ sung duyệt xuyên Shadow DOM (`collectElementsDeep`, `collectTextNodesDeep`, `closestDeep`) cho cả bộ tìm nút Cài đặt, tìm dòng `Usage` và trích xuất bảng hạn mức.
    - Loại bỏ thẻ `<a>` điều hướng và vùng logo bên trái khỏi danh sách nút cài đặt, nâng điểm SVG bánh răng 1-path và thêm fallback icon bọc `<div cursor:pointer>`; không reset bộ đếm `triedCandidateIndex` khi SPA `didFinish` lặp lại.
    - Cho phép đọc chữ `Usage` ở `<span>` nhỏ (`height >= 8`), gửi sự kiện chạm kèm `composed: true` + tọa độ tâm nút, đọc trực tiếp `activeLiveWebUrl` làm nguồn URL chính xác theo `/u/<N>/`, tăng timeout lên 24s và thu thập `__agGetUsageDiagnostics()`.
    - Nâng cấp `InteractiveUsageWebViewController` tự động đóng (`autoCloseOnCapture`) và trả về giao diện gốc ngay khi bắt được bảng `Usage`, kèm nút `"Đọc Ngay"`.
  - `ios/App/App/Sources/Views/LiquidGlassRootView.swift`: Đặt `QuotaProbeHostView` ở độ mờ `1.0` sau lớp khiên `Color(uiColor: .systemBackground)` (ẩn hoàn toàn khỏi mắt nhưng giữ nguyên WebKit rendering) và truyền `activeLiveWebUrl`.
  - `ios/App/App/Sources/Core/WorkspaceWebCoordinator.swift` & `Views/UsageTabView.swift`: Bổ sung `activeLiveWebUrl`, hiển thị gọn nút `Mở Usage Gốc` 1 dòng và `DisclosureGroup("Chi tiết chẩn đoán")` khi có lỗi.
  - `src/version.ts`, `ios/App/App.xcodeproj/project.pbxproj`, `.github/workflows/build-ipa.yml`: Nâng cấp lên `v1.2.1 (Build 38)`.
- **Lệnh hoàn tác mẫu:**
  ```bash
  git revert 583f0fe --no-edit
  ```

---

## [v1.2.0] - Build 37 - 2026-12-09
- **Commit:** `f16ac7e`
- **GitHub Actions Run:** `#48304558660` (success — Xcode 26.3 / `iphoneos26.2` SDK, `MinimumOSVersion = 18.0`)
- **Mục tiêu thay đổi tóm tắt:** Bổ sung tab **Hạn Mức** (`UsageTabView`) nằm ngay cạnh tab `Dự Án` (tổng 5 tab chuẩn Apple iOS 26+ Liquid Glass `TabView`), tự động theo dõi và hiển thị trực quan hạn mức sử dụng tài khoản Antigravity (`Gemini Models`, `Claude and GPT models`, giới hạn tuần `Weekly limit`, giới hạn `5h limit`, thời gian đặt lại `Resets in ...`, gói dịch vụ `Google AI Pro` / nâng cấp `AI Ultra`) mà không cần mở thủ công trong WebView.
- **Chi tiết kỹ thuật các file đã chỉnh sửa:**
  - `ios/App/App/Sources/Core/WorkspaceModelsAndStore.swift`: Bổ sung `AppTab.usage` (`"Hạn Mức"`, SF Symbol `speedometer`) ngay sau `.projects`.
  - `ios/App/App/Sources/Core/UsageQuotaService.swift`: Xây dựng `UsageQuotaSnapshot`, `UsageModelGroup`, `UsageLimitMetric`, `UsageProbeHostController` (`QuotaProbeHostView` nhúng nền trên key window), `InteractiveUsageSheetView` và `UsageQuotaService` dùng `WKWebView` nền chia sẻ `WKWebsiteDataStore.default()` với tài khoản `/u/<N>/` hiện hành, tự động mở `Settings -> Usage`, phân tích DOM theo tọa độ hiển thị (`TreeWalker` + `Range.getBoundingClientRect()`) và lưu cache theo từng Gmail.
  - `ios/App/App/Sources/Core/WorkspaceWebCoordinator.swift`: Bổ sung script thụ động `antigravityUsage` vào các tab workspace để bắt dữ liệu khi người dùng xem `Usage` trực tiếp trên web và đồng bộ context tài khoản/dự án sang `UsageQuotaService`.
  - `ios/App/App/Sources/Views/UsageTabView.swift`: Triển khai màn hình SwiftUI Liquid Glass (`NavigationStack`, `.toolbar`, `.refreshable`, vòng tiến độ `RingGaugeView`, `.flatScrollCard()`, 100% SF Symbols, 0 emoji).
  - `ios/App/App/Sources/Views/LiquidGlassRootView.swift` & `WorkspaceTabView.swift`: Gắn `QuotaProbeHostView` dưới nền `TabView`, thêm tab `.usage`, tự đồng bộ khi chạm tab, và thêm phím tắt ở menu tiện ích.
  - `ios/App/App.xcodeproj/project.pbxproj`, `.github/workflows/build-ipa.yml`, `src/version.ts`: Đăng ký `UsageQuotaService.swift` + `UsageTabView.swift` vào target `App`, nâng lên `v1.2.0 (Build 37)`.
- **Lệnh hoàn tác mẫu:**
  ```bash
  git revert f16ac7e --no-edit
  ```

---

## [v1.1.0] - Build 36 - 2026-12-09
- **Commit:** `2528e9c`
- **GitHub Actions Run:** `#48285025704` (success — Xcode 26.3 / `iphoneos26.2` SDK, `MinimumOSVersion = 18.0`)
- **Mục tiêu thay đổi tóm tắt:** Thiết kế lại toàn bộ giao diện native iOS theo chuẩn **Apple iOS 26+ Native SwiftUI Liquid Glass** (native `TabView`, `NavigationStack`, `.toolbar`, tái cấu trúc module SwiftUI, bộ 3 App Icon Light/Dark/Tinted), đồng thời bảo toàn 100% tính năng cốt lõi (`Keep-Alive WKWebView`, Back + lịch sử, Home, Reload, thông báo hoàn thành dự án v2, đồng bộ nền Auto-Sync, lưu bền vững chuyển đổi đa tài khoản Gmail, quét mã QR, trình tải về Safari & chia sẻ `.ipa`).
- **Chi tiết kỹ thuật các file đã chỉnh sửa:**
  - `ios/App/App/Sources/Theme/LiquidGlassStyle.swift`: Tầng helper Liquid Glass tương thích `iOS 26+` (`#if compiler(>=6.2)` + `#available(iOS 26.0, *)` dùng `GlassEffectContainer`, `.glassEffect`, `.buttonStyle(.glass / .glassProminent)`, `.tabBarMinimizeBehavior`) và fallback an toàn `.ultraThinMaterial` cho `iOS 18–25`; thêm `FlatScrollCardStyle` tuân thủ quy tắc chống lồng kính (No Nested Glass).
  - `ios/App/App/Sources/Core/WorkspaceModelsAndStore.swift`: Tách `AppTab` (4 tab gốc: `Không Gian`, `Dự Án`, `Tải Về`, `Cài Đặt`), `RemoteWorkspace`, `WorkspaceStore`, `DownloadItem`, và `DownloadManager` (`ObservableObject`).
  - `ios/App/App/Sources/Core/WorkspaceWebCoordinator.swift`: Xây dựng `KeepAliveContainerViewController`, `KeepAliveWebContainerView` và `WorkspaceEngine` kế thừa 100% engine WKWebView zero-reload, watcher phát hiện hoàn thành hội thoại v2, theo dõi tài khoản Google (`WIZ_global_data.oPEP7c`, `/u/<N>/`, `readActiveAccountState()`, `AccountChooser` recovery, `flushWebViewPersistence()`), Auto-Sync nền, và phát hiện tải tệp/lỗi 403.
  - `ios/App/App/Sources/Views/{LiquidGlassRootView,WorkspaceTabView,ProjectsTabView,DownloadsTabView,SettingsTabView,QRScannerRepresentable}.swift`: Triển khai giao diện SwiftUI gốc với `TabView(selection:)` + `Tab(...)` hỗ trợ thấu kính khúc xạ quang học iOS 26+, `NavigationStack` + `.toolbar` chuẩn Apple (`.topBarLeading`, `Menu` `.topBarTrailing`, `.confirmationAction`), chế độ toàn màn hình có nút khôi phục nổi, `ScrollView` cuộn xuyên sau thanh tab dùng thẻ phẳng `.flatScrollCard()`, 100% SF Symbols và 0 emoji.
  - `ios/App/App/AppDelegate.swift`: Rút gọn làm điểm khởi chạy `UIHostingController(rootView: LiquidGlassRootView(...))` và chuyển tiếp vòng đời nền/foreground/thông báo tới `WorkspaceEngine`.
  - `ios/App/App/Assets.xcassets/AppIcon.appiconset/`: Cập nhật đủ 3 biến thể `1024x1024` (`AppIcon-Light.png` RGB, `AppIcon-Dark.png` RGBA trong suốt, `AppIcon-Tinted.png` RGBA đơn sắc) và `Contents.json`.
  - `ios/App/App.xcodeproj/project.pbxproj` & `ios/App/Podfile`: Đăng ký 9 tệp Swift mới trong target `App`, nâng `IPHONEOS_DEPLOYMENT_TARGET = 18.0`, `SWIFT_VERSION = 5.10`, `MARKETING_VERSION = 1.1.0`, `CURRENT_PROJECT_VERSION = 36`.
  - `.github/workflows/build-ipa.yml`: Tự động chọn `Xcode_26*.app` trên `macos-15`, in `xcodebuild -version` + `xcrun --show-sdk-version --sdk iphoneos`, cập nhật mô tả bản dựng `v1.1.0` không emoji.
  - `src/version.ts`: Cập nhật lên `v1.1.0 (Build 36)`.
- **Lệnh hoàn tác mẫu:**
  ```bash
  git revert 2528e9c --no-edit
  ```

---

## [v1.0.0] - Build 35 - 2026-12-01
- **Commit:** `df6d81c`
- **GitHub Actions Run:** `#46578089174` (success)
- **Mục tiêu thay đổi tóm tắt:** Khắc phục triệt để lỗi tự động quay lại tài khoản Gmail cũ khi thoát và mở lại ứng dụng sau khi người dùng đã chuyển sang tài khoản Gmail khác trong Antigravity; Lưu bền vững cả chỉ mục phiên đa tài khoản (`/u/<index>/`) lẫn email tài khoản Google (`WIZ_global_data.oPEP7c`), bảo toàn tài khoản đang chọn qua khởi động lại app, nút Home, tải lại trang và Auto-Sync nền.
- **Chi tiết kỹ thuật các file đã chỉnh sửa:**
  - `ios/App/App/AppDelegate.swift`:
    - **Mô hình & Lưu trữ đa tài khoản (`RemoteWorkspace` & `WorkspaceStore`):**
      - Bổ sung `sessionIndex: String?` và `isAccountExplicitlySelected: Bool?` (tương thích ngược `Codable`), bỏ gán cứng mặc định `accountEmail` cũ ở `defaultWorkspace`.
      - Thêm các hàm chuẩn hóa URL tài khoản Google: `extractSessionIndex(from:)`, `extractEmailHint(from:)`, `applySessionIndex(_:accountEmail:clearEmail:to:)`, `cleanContinueTargetUrl(from:)`, cập nhật `parseGoogleRemoteUrl(_:)`.
    - **Theo dõi chuyển đổi tài khoản thời gian thực & Chống mất phiên khi thoát app:**
      - Nâng cấp `watcherScriptSource` theo dõi `window.WIZ_global_data.oPEP7c`, `sessionStorage['agy.oauth.last_session_index']`, đường dẫn `/u/<N>/` và sự kiện click trong thanh tài khoản Google (`.boqOnegoogleliteOgbOneGoogleBar`).
      - Bổ sung `popupScriptSource` theo dõi trực tiếp cú chạm chọn Gmail bên trong popup/iframe `ogs.google.com` và `accounts.google.com` (`accountSwitchIntent`).
      - Kết hợp `WKNavigationDelegate` (`trackAccountNavigation`, `didFinish`) tự động ghi nhận ngay lập tức khi người dùng đổi tài khoản, đăng nhập thêm Gmail mới, hoặc đăng xuất (`Logout`/`Signout`).
      - Ép đồng bộ `UserDefaults.standard.synchronize()` và đánh thức tiến trình `WKWebsiteDataStore.default().httpCookieStore` (`flushWebViewPersistence()`) mỗi khi đổi tài khoản, khi app vào nền (`handleAppDidEnterBackground`) và khi thoát app (`applicationWillTerminate`).
    - **Bảo toàn tài khoản mới qua Mọi Luồng Tải Lại & Tự Khôi Phục:**
      - Xây dựng `buildEffectiveUrl(for:)` và `reloadWebViewPreservingAccount(_:for:)` cho khởi động nguội (`ensureWebView`), nút `Home` (`handleGoHome`), nút tải lại (`handleReloadActiveTab`), và Auto-Sync khi quay lại từ đa nhiệm (`wakeUpAndAutoSyncWebViews`).
      - Bổ sung cơ chế tự khôi phục 1 lần qua `AccountChooser?Email=<savedEmail>` nếu phát hiện tài khoản khi mở lại app không khớp Gmail người dùng đã lưu.
    - **Nâng cấp mục Cài Đặt (`ModernSettingsMenuViewController` & `navigateToGoogleLogin`):**
      - Hiển thị rõ Gmail đang lưu ngay dưới mục **"Chuyển Tài Khoản Google"** (giao diện phẳng SF Symbols, 0 emoji) và điều hướng trực tiếp tới `AccountChooser?continue=...` để quay lại Antigravity sau khi chọn tài khoản mới.
      - Cập nhật header menu lên `v1.0.0 (Build 35)`.
  - `src/types/index.ts` & `src/services/workspaceStore.ts`: Đồng bộ trường `sessionIndex`, `isAccountExplicitlySelected` và bỏ gán cứng `accountEmail` cũ cho workspace mặc định Web.
  - `src/version.ts`: Nâng cấp lên `Build 35` (`v1.0.0 (Build 35)`).
  - `ios/App/App.xcodeproj/project.pbxproj`: Đồng bộ `CURRENT_PROJECT_VERSION = 35`.
- **Lệnh hoàn tác mẫu:**
  ```bash
  git revert df6d81c --no-edit
  ```

---

## [v1.0.0] - Build 34 - 2026-11-18
- **Commit:** `b23e70d`
- **GitHub Actions Run:** `#44229904951` (success)
- **Mục tiêu thay đổi tóm tắt:** Khắc phục triệt để lỗi hệ thống thông báo không ổn định (hay nhảy thông báo giả khi mở app/tải lại trang và bỏ sót hoặc không bắn thông báo khi một đoạn hội thoại thực sự hoàn thành); Nâng cấp bộ phát hiện hoàn thành hội thoại v2 đa tín hiệu kèm màng chắn chống báo giả khi khởi động, chuyển trang hoặc đồng bộ nền.
- **Chi tiết kỹ thuật các file đã chỉnh sửa:**
  - `ios/App/App/AppDelegate.swift`:
    - **Chống nhảy thông báo giả khi vào app / tải lại / chuyển trang (Launch, Resume & Navigation Guard):**
      - Bổ sung cơ chế cửa sổ ổn định phía Native (`suppressNotificationUntil` + `suppressNotifications(for:resetWebViewWatcher:)`) và phía JS (`SETTLE_INITIAL_MS = 5500ms`, `SETTLE_ROUTE_MS = 3500ms`).
      - Tự động khóa báo giả và reset trạng thái watcher khi mở ứng dụng, quay lại từ đa nhiệm (kể cả khi Auto-Sync reload), tải lại trang, quay về Home, bấm Back, đổi tab dự án hoặc chuyển route SPA (`pushState`, `replaceState`, `popstate`).
      - Xóa badge icon ứng dụng khi quay lại foreground (`applicationIconBadgeNumber = 0`).
      - Đổi `forMainFrameOnly: true` để tránh script chạy trùng trong các iframe ẩn.
    - **Bộ phát hiện hoàn thành hội thoại v2 chính xác cao (Multi-Signal Completion Engine):**
      - Loại bỏ hoàn toàn cách quét `document.body.innerText` tìm từ khóa `thinking`/`executing` (vốn gây kẹt trạng thái `isBusy = true` vĩnh viễn khi lịch sử chat có chứa các từ này) và loại bỏ bắt chung `[role="progressbar"]` (vốn bắt nhầm loading spinner lúc tải trang).
      - Kết hợp 4 tín hiệu chính xác:
        1. Nút Stop/Cancel hiển thị thực tế trong giao diện chat (bao gồm cả biểu tượng vuông `<rect>` ở thanh nhập liệu đáy). Tự động hủy thông báo nếu chính người dùng chủ động bấm Stop.
        2. Phần tử trạng thái hoạt động nhỏ gọn hiển thị trực tiếp (`role="status"`, `aria-live`, `data-state="running"`, `"X tasks running"` giới hạn độ dài `<= 65` ký tự, loại trừ text quá khứ và skeleton toàn màn hình).
        3. Theo dõi dòng nội dung streaming thời gian thực bằng `MutationObserver` kết hợp sự kiện gửi câu hỏi (phím Enter / nút Gửi).
        4. Cầu nối `window.Notification` chuyển tiếp trực tiếp thông báo gốc từ trang web (nếu có) sang Native iOS.
      - Thêm ngưỡng xác nhận ổn định liên tục `IDLE_CONFIRM_MS = 2800ms` kết hợp kiểm tra cùng URL (`location.href === busyUrl`) và chống lặp `NOTIFY_COOLDOWN_MS = 8000ms` giúp không bị bắn sớm giữa các bước gọi tool của Agent.
    - **Định danh chính xác dự án & tối ưu hiển thị Foreground/Background:**
      - Xác định đúng dự án nguồn thông qua `message.webView` (`sourceWebView`) thay vì chỉ lấy tab đang mở.
      - Khi đang ở trong app (`.active`): hiện biểu ngữ nổi in-app mượt mà kèm âm báo và rung haptic (không chồng 2 biểu ngữ đè lên nhau); Khi ở nền (`.background`/`.inactive`) hoặc bấm nút Thử Nghiệm (`isTest: true`): bắn thông báo hệ thống `UNUserNotificationCenter`.
      - Cập nhật header menu cài đặt lên `v1.0.0 (Build 34)`.
  - `src/components/SettingsModal.tsx`: Bổ sung cờ `isTest: true` cho nút thử nghiệm thông báo để luôn kích hoạt tức thì khi người dùng kiểm tra.
  - `src/version.ts`: Nâng cấp lên `Build 34` (`v1.0.0 (Build 34)`).
  - `ios/App/App.xcodeproj/project.pbxproj`: Đồng bộ `CURRENT_PROJECT_VERSION = 34`.
- **Lệnh hoàn tác mẫu:**
  ```bash
  git revert b23e70d --no-edit
  ```

---

## [v1.0.0] - Build 33 - 2026-11-17
- **Commit:** `1541565`
- **GitHub Actions Run:** `#44107500754` (success)
- **Mục tiêu thay đổi tóm tắt:** Thay thế nút `+` (Quét mã QR) trên thanh Dock thành nút Home (Trang Chủ) để quay trở lại trang ban đầu khi mới vào ứng dụng (giao diện danh sách dự án, cuộc hội thoại ghim và khung chat ban đầu); Đồng thời di dời tính năng Quét mã QR kết nối dự án mới vào bên trong menu Cài Đặt (Settings) theo đúng nhu cầu sử dụng của người dùng.
- **Chi tiết kỹ thuật các file đã chỉnh sửa:**
  - `ios/App/App/AppDelegate.swift`:
    - **Nút Home trên thanh Dock (Native iOS):**
      - Thay thế `addButton` thành `homeButton` trên thanh dock nổi; sử dụng biểu tượng phẳng SF Symbols `house` với nền mềm xanh dương tinh tế.
      - Thiết lập kích thước 30x30pt, bo góc mượt mà 15pt chuẩn capsule Apple.
      - Xây dựng hàm điều hướng `handleGoHome()`: Khi người dùng bấm nút Home, ứng dụng phát phản hồi xúc giác nhẹ (`UIImpactFeedbackGenerator`), gia hạn hẹn giờ tự ẩn dock nếu đang ở chế độ autohide, và điều hướng WKWebView quay về trang chủ ban đầu của dự án (`ws.url` / `https://antigravity.google.com`). Áp dụng kỹ thuật điều hướng mượt qua JavaScript SPA `window.location.href` kèm fallback `load(URLRequest)` đảm bảo 100% trở về trang ban đầu.
    - **Di dời tính năng Quét mã QR vào Cài Đặt (Settings Menu):**
      - Mở rộng giao thức `ModernSettingsMenuDelegate` thêm hàm `menuDidRequestQRScanner()`.
      - Kết nối sự kiện mở trình quét mã QR camera từ menu cài đặt (`MainViewController` gọi `handleAddWorkspace()`).
      - Tại `ModernSettingsMenuViewController`:
        - Trong khối **THAO TÁC NHANH** (Quick Actions): Thêm card "Quét QR" với biểu tượng `qrcode.viewfinder`, màu tím pastel phẳng hiện đại.
        - Trong khối **TAB HIỆN TẠI** (Workspace Actions): Bổ sung thêm một hàng nút bấm trực quan "Quét Mã QR Thêm Dự Án Mới" với chevron điều hướng sang camera quét mã.
      - Cập nhật số hiệu bản dựng trong phần header menu cài đặt lên `v1.0.0 (Build 33)`.
    - **Xử lý thông điệp native WKScriptMessageHandler:**
      - Bổ sung lệnh nhận diện `goHome` qua `antigravityNative` cho cả hai kiểu dữ liệu (chuỗi String và từ điển Dictionary) để kích hoạt `handleGoHome()`.
  - `src/components/FloatingDock.tsx`:
    - Chuyển đổi nút thêm dự án thành nút Home: thay thế `PlusIcon` bằng `HomeIcon` (`@heroicons/react/24/outline`).
    - Thay thế thuộc tính `onOpenScanner` thành `onGoHome`.
    - Đặt tiêu đề hiển thị: "Trang chủ dự án ban đầu" và nhãn "Trang Chủ".
  - `src/App.tsx`:
    - Quản lý trạng thái `homeResetKeys` cho từng workspace để kích hoạt làm mới khung frame về URL gốc khi bấm Home.
    - Xây dựng hàm `handleGoHome`: gửi tin nhắn `goHome` qua cầu nối Native WKScriptMessage nếu đang chạy iOS app, đồng thời cập nhật `homeResetKeys` để reset iframe về `ws.url` và rung phản hồi haptic.
    - Truyền `onGoHome={handleGoHome}` vào `FloatingDock` và `resetKey` vào `KeepAliveContainer`.
  - `src/components/KeepAliveContainer.tsx`:
    - Bổ sung thuộc tính `resetKey?: number` để làm mới key của iframe khi người dùng yêu cầu quay về trang chủ ban đầu.
  - `src/components/SettingsModal.tsx`:
    - Củng cố nút "Quét QR" trong khối Thao Tác Nhanh (`QrCodeIcon`).
    - Bổ sung thêm thẻ chuyên biệt "Quét Mã QR Thêm Dự Án" với nút bấm "Mở Quét QR" màu tím tím pastel phẳng, kết nối trực tiếp đến camera quét mã.
  - `src/version.ts`: Tự động nâng cấp lên `Build 33` (`v1.0.0 (Build 33)`).
  - `ios/App/App.xcodeproj/project.pbxproj`: Đồng bộ `CURRENT_PROJECT_VERSION = 33`.
- **Lệnh hoàn tác mẫu:**
  ```bash
  git revert 1541565 --no-edit
  ```

---

## [v1.0.0] - Build 32 - 2026-11-17
- **Commit:** `ab5824f`
- **GitHub Actions Run:** `#44096588586` (success)
- **Mục tiêu thay đổi tóm tắt:** Khắc phục triệt để lỗi giao diện không tự phóng to vừa khung màn hình khi thanh dock được tự động ẩn ở cạnh trái hoặc cạnh phải; Khi dock thu nhỏ về hai cạnh bên, toàn bộ khung hiển thị webview và chat box tự động mở rộng 100% toàn bộ chiều ngang màn hình (loại bỏ hoàn toàn khoảng đen thụt lề 56pt), mang lại trải nghiệm xem tràn viền hoàn hảo như khi ẩn ở cạnh đáy.
- **Chi tiết kỹ thuật các file đã chỉnh sửa:**
  - `ios/App/App/AppDelegate.swift`:
    - **Tự động phóng to toàn màn hình khi dock ẩn ở cạnh Trái/Phải (Dynamic Width Recovery):**
      - Cập nhật hàm `updateContainerConstraints(animated:)`:
        - Khi dock ở cạnh Trái (`.left`): Nếu dock thu nhỏ (`isDockMinimized == true`), `leadingConstant` tự động chuyển về `0` (thay vì cố định 56pt), cho phép webview mở rộng tràn sang sát mép trái màn hình; Khi dock mở lại, thụt lề 56pt để tránh che khuất nội dung.
        - Khi dock ở cạnh Phải (`.right`): Nếu dock thu nhỏ (`isDockMinimized == true`), `trailingConstant` tự động chuyển về `0` (thay vì cố định -56pt), cho phép webview mở rộng tràn sang sát mép phải màn hình; Khi dock mở lại, thụt lề -56pt tương ứng.
        - `bottomConstant` khi dock ở cạnh trái/phải luôn giữ ở `0` (sát đường an toàn của Home Indicator), tạo khung hiển thị vuông vắn, rộng rãi nhất.
      - Hiệu ứng chuyển đổi giữa thu nhỏ và mở rộng được thực hiện mượt mà bằng lò xo `UIView.animate` với damping 0.85.
  - `src/version.ts`: Nâng cấp lên `Build 32` (`v1.0.0 (Build 32)`).
  - `ios/App/App.xcodeproj/project.pbxproj`: Đồng bộ `CURRENT_PROJECT_VERSION = 32`.
- **Lệnh hoàn tác mẫu:**
  ```bash
  git revert ab5824f --no-edit
  ```

---

## [v1.0.0] - Build 31 - 2026-11-17
- **Commit:** `a6f8b21`
- **GitHub Actions Run:** `#43998309512` (success)
- **Mục tiêu thay đổi tóm tắt:** Tinh chỉnh vị trí và kích thước dock tương tự như Safari, tuyệt đối không đè lên thanh điều hướng Home Indicator của iPhone (Neo dock cách đường safe area đáy 4pt, tạo khoảng trống 23pt an toàn phía trên thanh gạt home); Đồng thời tối ưu kích thước thanh ngang khi dock thu nhỏ mỏng hơn (chỉ dày 5pt, góc bo cong 2.5pt siêu mỏng như thanh grabber của Apple) với vùng cảm ứng mở rộng 80x44pt giúp chạm mở cực kỳ mượt mà.
- **Chi tiết kỹ thuật các file đã chỉnh sửa:**
  - `ios/App/App/AppDelegate.swift`:
    - **Không đè lên thanh điều hướng iPhone (Home Indicator Clearance):**
      - Neo `dockContainerView.bottomAnchor` vào `view.safeAreaLayoutGuide.bottomAnchor, constant: -4` (thay vì neo vào `view.bottomAnchor`).
      - Nhờ đó, dock luôn nằm phía trên thanh gạt điều hướng của iPhone với khoảng cách an toàn rộng hơn 20pt, giải phóng hoàn toàn thanh gạt điều hướng Home Indicator của iOS.
      - Chiều cao dock 44pt, `cornerRadius = 22` dạng capsule hoàn hảo đúng chuẩn Apple Safari.
    - **Kích thước dock khi thu nhỏ mỏng hơn (Ultra-Slim 5pt Grabber Handle):**
      - Nâng cấp `miniDockTabButton` thành `SlimMiniDockButton` (kế thừa `UIButton` với vùng chạm `bounds.insetBy(dx: -20, dy: -18)` lên tới 80x44pt).
      - Kích thước thanh khi thu nhỏ giảm từ 16pt xuống siêu mỏng **5pt** (rộng 46pt, cao 5pt, cornerRadius 2.5pt dạng thanh gạt pill).
      - Neo tại `safeAreaLayoutGuide.bottomAnchor, constant: -4`, hoàn toàn không đè lên thanh điều hướng của iPhone.
      - Bỏ icon bên trong thanh mỏng để có giao diện phẳng thủy tinh mờ tinh tế và sắc nét.
    - **Tối ưu khung chat (Safari Dynamic Viewport Offset):**
      - `containerBottomConstraint` neo vào `safeAreaLayoutGuide.bottomAnchor`:
        - Khi dock mở: dừng tại `-54pt` (cách đỉnh dock 6pt), giữ cho khung chat Gemini `Ask anything...` và nút bấm nằm trọn vẹn và thông thoáng phía trên dock y hệt Safari.
        - Khi dock thu nhỏ: dừng tại `-15pt`, mở rộng tối đa không gian đọc nội dung.
  - `src/components/FloatingDock.tsx`:
    - Giảm độ dày nút dock thu nhỏ trong web xuống `px-2.5 py-1 text-[11px]` thanh thoát và mỏng hơn.
  - `src/version.ts`: Nâng cấp lên `Build 31` (`v1.0.0 (Build 31)`).
  - `ios/App/App.xcodeproj/project.pbxproj`: Đồng bộ `CURRENT_PROJECT_VERSION = 31`.
- **Lệnh hoàn tác mẫu:**
  ```bash
  git revert a6f8b21 --no-edit
  ```

---

## [v1.0.0] - Build 30 - 2026-11-17
- **Commit:** `127d243`
- **GitHub Actions Run:** `#43996891307` (success)
- **Mục tiêu thay đổi tóm tắt:** Hạ thấp vị trí thanh Dock và thanh ngang thu nhỏ (Mini Dock Handle Pill) ôm sát cạnh đáy màn hình chuẩn phong cách Apple Safari trên iOS; Thiết kế cơ chế viewport động (Safari-like Dynamic Viewport Offset) tự động chừa không gian đệm an toàn bên trên dock, đảm bảo 100% khung nhập liệu chat ("Ask anything...", nút microphone, nút gửi) của Google Antigravity / Gemini và các trang web không bao giờ bị che khuất; Tích hợp cơ chế tự động ẩn dock khi bàn phím ảo iOS xuất hiện.
- **Chi tiết kỹ thuật các file đã chỉnh sửa:**
  - `ios/App/App/AppDelegate.swift`:
    - **Hạ thấp vị trí Dock & Mini Dock Handle:**
      - Đưa `dockContainerView` xuống sát cạnh đáy màn hình: `bottomAnchor` liên kết với `view.bottomAnchor` với khoảng cách đệm ôm sát thanh Home Indicator (`12pt` trên thiết bị có Face ID, `6pt` trên Touch ID/iPad) thay vì bị đẩy lên quá cao (+42pt) như trước.
      - Chiều cao dock tối ưu về chuẩn toolbar iOS 44pt.
      - Thanh ngang khi thu nhỏ (`miniDockTabButton`): Đưa xuống sát cạnh đáy (`view.bottomAnchor, constant: -6`), kích thước 60x16pt, cornerRadius 8pt; Đảm bảo khi dock mở thì thanh mini được ẩn hoàn toàn (`isHidden = true`, `alpha = 0`), không bao giờ bị thò ra phía sau dock.
    - **Cơ chế chừa không gian cho khung chat (Safari-like Dynamic Viewport Offset):**
      - Chuyển đổi các ràng buộc của `containerView` thành ràng buộc động (`containerLeadingConstraint`, `containerTrailingConstraint`, `containerBottomConstraint`).
      - Hàm `updateContainerConstraints(animated:)`: Tự động tính toán điểm dừng đáy của khung hiển thị webview theo trạng thái dock:
        - Khi dock mở ở cạnh đáy: Khung webview tự động dừng phía trên dock (cách đỉnh dock 6pt, `bottomConstant = -(44 + 12 + 6) = -62pt`), giúp toàn bộ khung chat và các nút thao tác luôn nằm trọn vẹn và nổi bật ngay trên thanh dock, tương tự như thanh địa chỉ của Safari.
        - Khi dock thu nhỏ (Auto-Hide / Minimized): Khung webview tự động mở rộng xuống đáy (`bottomConstant = -26pt`), tạo không gian tối đa cho nội dung hội thoại.
        - Khi chế độ toàn màn hình: Khung webview mở rộng toàn bộ màn hình.
        - Khi dock ở cạnh trái/phải: Khung webview tự động thụt lề 56pt tương ứng để không bị che bởi dock dọc.
      - Cập nhật đồng bộ trong `viewDidLayoutSubviews()`, `applyDockLayout()`, `minimizeDock()`, `expandDock()`, `toggleFullscreen()`.
    - **Tương thích hoàn hảo với bàn phím iOS (Keyboard Handling):**
      - Đăng ký lắng nghe `UIResponder.keyboardWillShowNotification` và `keyboardWillHideNotification`: Khi người dùng chạm vào khung chat để gõ phím, dock tự động ẩn mượt mà để nhường 100% không gian cho bàn phím ảo và khung chat; Khi đóng bàn phím, dock tự động khôi phục trạng thái cũ.
  - `src/App.tsx`:
    - Bọc `KeepAliveContainer` với padding-bottom động `pb-[56px]` khi không ở chế độ toàn màn hình, đảm bảo tính đồng bộ hoàn hảo ngay cả khi chạy trên nền tảng Web preview.
  - `src/version.ts`: Nâng cấp lên `Build 30` (`v1.0.0 (Build 30)`).
  - `ios/App/App.xcodeproj/project.pbxproj`: Đồng bộ `CURRENT_PROJECT_VERSION = 30`.
- **Lệnh hoàn tác mẫu:**
  ```bash
  git revert 127d243 --no-edit
  ```

---

## [v1.0.0] - Build 29 - 2026-11-16
- **Commit:** `7874fec`
- **GitHub Actions Run:** `#43910755282` (success)
- **Mục tiêu thay đổi tóm tắt:** Loại bỏ 100% icon emoji trong toàn bộ ứng dụng (cả Web UI và Native iOS), chuyển đổi sang phong cách thiết kế phẳng hiện đại (Flat UI) chuẩn Apple iOS 18 và đồng bộ hoàn toàn với hệ thống icon Heroicons chính thức (`@heroicons/react`); Bổ sung điều khoản kỷ luật thiết kế Flat UI & Heroicons vĩnh viễn vào `PROJECT_RULES.md`.
- **Chi tiết kỹ thuật các file đã chỉnh sửa:**
  - `PROJECT_RULES.md`:
    - Bổ sung **Điều khoản 5: QUY TẮC THIẾT KẾ GIAO DIỆN PHẲNG & HỆ THỐNG ICON HEROICONS (BẮT BUỘC - KHÔNG DÙNG EMOJI)**.
    - Cấm vĩnh viễn việc sử dụng emoji trong bất kỳ nút bấm, menu, thanh dock, action sheet, alert, toast hay nhãn nào.
    - Bắt buộc dùng Heroicons (`@heroicons/react`) cho Web và SF Symbols / Heroicons vector phẳng cho iOS.
    - Cập nhật checklist kiểm tra trước khi bàn giao.
  - `ios/App/App/AppDelegate.swift`:
    - Loại bỏ toàn bộ emoji trong toàn bộ mã nguồn Swift:
      - Loại bỏ `🎉` khỏi toast title ("Hội Thoại Hoàn Thành").
      - Loại bỏ `📁` và `🎉` khỏi tiêu đề thông báo đẩy hệ thống ("Dự Án: ...").
      - Loại bỏ `📥` khỏi toast tải tệp.
      - Loại bỏ `🚀` và `📂` khỏi header buttons trong `SafariDownloadManagerViewController`.
      - Loại bỏ các emoji `🚀`, `📂`, `✏️`, `📋`, `🗑️`, `👁️` trong action sheets tải về (`showIpaActionSheet`, `showGeneralFileActionSheet`), thay bằng typography sắc nét kết hợp Apple SF Symbols vector phẳng.
      - Loại bỏ `⬇️`, `⬅️`, `➡️` trong segment chọn vị trí dock.
      - Loại bỏ `👁️`, `⏱️` trong segment chọn chế độ hiển thị dock.
      - Loại bỏ `🎉` trong alert kiểm tra chuông thông báo.
  - `src/components/IPAManagerModal.tsx`:
    - Thay thế emoji ở các tab điều hướng (`📦 Bản Cài Ứng Dụng`, `🌐 Tải IPA Dự Án Khác`) bằng Heroicons chính thức (`<ArrowDownTrayIcon>`, `<GlobeAltIcon>`).
  - `src/components/SettingsModal.tsx`:
    - Thay thế emoji trong các nút chọn Vị trí dock (`⬇️`, `⬅️`, `➡️`) bằng Heroicons phẳng (`ArrowDownCircleIcon`, `ArrowLeftCircleIcon`, `ArrowRightCircleIcon`).
    - Thay thế emoji trong các nút chọn Chế độ hiển thị dock (`👁️`, `⏱️`) bằng Heroicons phẳng (`EyeIcon`, `ClockIcon`).
    - Loại bỏ emoji trong chuỗi thông báo thử nghiệm.
  - `src/components/FloatingDock.tsx`:
    - Thay thế ký tự `▴` khi thu gọn bằng `<ChevronUpIcon>`.
  - `src/version.ts`: Nâng cấp lên `Build 29` (`v1.0.0 (Build 29)`).
  - `ios/App/App.xcodeproj/project.pbxproj`: Đồng bộ `CURRENT_PROJECT_VERSION = 29`.
- **Lệnh hoàn tác mẫu:**
  ```bash
  git revert 7874fec --no-edit
  ```

---

## [v1.0.0] - Build 28 - 2026-11-16
- **Commit:** `3adc59e`
- **GitHub Actions Run:** `#43906197821` (success)
- **Mục tiêu thay đổi tóm tắt:** Khắc phục triệt để lỗi WKWebView mở và hiển thị file IPA/nén dạng ký tự nhị phân thô (`PK... Payload/Runner.app/...`) bằng cơ chế chặn download an toàn và tự động khôi phục giao diện; Bổ sung tùy biến linh hoạt vị trí thanh Dock (Cạnh dọc bên trái / Cạnh dọc bên phải / Cạnh đáy) và chế độ hiển thị Dock (Luôn hiện / Tự động ẩn kèm mini handle pill mở rộng) trên cả Native iOS và Web UI.
- **Chi tiết kỹ thuật các file đã chỉnh sửa:**
  - `ios/App/App/AppDelegate.swift`:
    - **Khắc phục lỗi hiển thị tệp nhị phân IPA / Archive (`PK...`):**
      - Nâng cấp `isDownloadableUrl(_:)`: Mở rộng nhận diện mọi định dạng tệp tải về (`.ipa`, `.zip`, `.deb`, `.tar`, `.gz`, `.tgz`, `.7z`, `.rar`, `.dmg`, `.pkg`, `.pdf`, `.apk`, `.dylib`, `.mobileconfig`, `.bin`, `.iso`) trong đường dẫn, tham số truy vấn (`filename=`), hỗ trợ cả định dạng mã hóa ký tự URL `%2eipa` và URL release download.
      - Nâng cấp `webView(_:decidePolicyFor navigationResponse:)`:
        - Kiểm tra tiêu đề `Content-Disposition`: Nếu chứa `attachment` hoặc tên file tải về, trích xuất chính xác tên file và hủy điều hướng (`.cancel`), chuyển ngay sang hộp thoại tải về chuẩn Safari.
        - Kiểm tra `MIME type`: Chặn toàn bộ các kiểu dữ liệu nhị phân/nén (`application/octet-stream`, `binary/octet-stream`, `application/x-itunes-ipa`, `application/zip`, `application/x-zip-compressed`, v.v.) và khi `canShowMIMEType == false`. Tuyệt đối không cho phép WKWebView giải mã và hiển thị nhị phân dưới dạng văn bản rác trên màn hình.
      - Bổ sung cơ chế tự phục hồi an toàn trong `webView(_:didFinish:)`: Tự động kiểm tra 10 ký tự đầu của DOM, nếu phát hiện tiền tố `PK` (dấu hiệu zip/IPA bị hiển thị dạng văn bản), hệ thống lập tức kích hoạt tải tệp và tự động lùi về trang trước (`goBack()`) hoặc tải lại URL an toàn của workspace, giúp màn hình người dùng luôn sạch sẽ.
    - **Tùy biến vị trí thanh Dock (Left vertical / Right vertical / Bottom):**
      - Thêm `enum DockPosition: String` (`.bottom`, `.left`, `.right`), lưu trạng thái vào `UserDefaults` (`ag_dock_position`).
      - Hàm `applyDockLayout(for:animated:)`:
        - Chế độ `.bottom`: Dock nằm ngang ở cạnh đáy màn hình, trên home indicator, các tab hiển thị đầy đủ tên project.
        - Chế độ `.left` / `.right`: Dock chuyển thành thanh nang dọc 48pt ở cạnh trái hoặc phải, căn giữa theo chiều dọc.
        - Khi ở chế độ dọc: Các tab dự án tự động chuyển thành nút huy hiệu squircle 34x34pt hiển thị chữ cái đầu viết hoa của project (vd: `A` cho `antigravity-app`, `L` cho `LANMonitor`, `R` cho `Runner`) với viền sáng xanh khi active, nhấn giữ vẫn hiển thị đầy đủ menu quản lý tab.
      - Hàm `updateWebViewInsets()`: Tự động điều chỉnh khoảng đệm cuộn (`contentInset` & `scrollIndicatorInsets`) tương ứng với vị trí dock (left: 58pt, right: 58pt, bottom: 64pt), đảm bảo nội dung webview không bao giờ bị dock che khuất.
    - **Chế độ hiển thị Dock (Luôn Hiện / Tự Động Ẩn):**
      - Thêm `enum DockDisplayMode: String` (`.always`, `.autohide`), lưu trạng thái vào `UserDefaults` (`ag_dock_display_mode`).
      - Ở chế độ `.autohide`: Sau 4.5 giây không tương tác, dock tự động trượt ẩn vào cạnh màn hình và để lại một thanh điều khiển thu nhỏ thủy tinh (`miniDockTabButton`) với icon mũi tên mảnh (`chevron`). Chạm vào thanh mini sẽ lập tức bung dock ra với hiệu ứng lò xo mượt mà và rung phản hồi.
      - Tương tác với dock hoặc chuyển tab tự động gia hạn bộ đếm thời gian.
    - **Tích hợp vào Modern Settings Sheet (`ModernSettingsMenuViewController`):**
      - Bổ sung khu vực **"VỊ TRÍ & HIỂN THỊ DOCK"**:
        - Phân đoạn chọn Vị trí Dock: `[ ⬇️ Đáy | ⬅️ Cạnh Trái | ➡️ Cạnh Phải ]`.
        - Phân đoạn chọn Chế độ hiển thị: `[ 👁️ Luôn Hiện | ⏱️ Tự Động Ẩn ]`.
      - Chuyển đổi trạng thái có hiệu ứng động và áp dụng tức thì.
  - `src/components/IPAManagerModal.tsx`:
    - Thay thế liên kết trực tiếp bằng lệnh gọi native bridge `action: 'downloadUrl'` với tên file cụ thể, đảm bảo bấm tải IPA sẽ kích hoạt trình quản lý tải về Safari ngầm thay vì điều hướng làm hỏng trang webview.
  - `src/components/SettingsModal.tsx`:
    - Bổ sung giao diện tùy chọn Vị trí Dock (Đáy / Cạnh Trái / Cạnh Phải) và Chế độ hiển thị (Luôn Hiện / Tự Động Ẩn), đồng bộ dữ liệu hai chiều với native iOS.
  - `src/version.ts`: Nâng cấp lên `Build 28` (`v1.0.0 (Build 28)`).
  - `ios/App/App.xcodeproj/project.pbxproj`: Đồng bộ `CURRENT_PROJECT_VERSION = 28`.
- **Lệnh hoàn tác mẫu:**
  ```bash
  git revert 3adc59e --no-edit
  ```

---

## [v1.0.0] - Build 27 - 2026-11-16
- **Commit:** `51f5f18`
- **GitHub Actions Run:** `#43899466322` (success)
- **Mục tiêu thay đổi tóm tắt:** Khắc phục triệt để lỗi không tự động load dữ liệu mới nhất khi chuyển đa nhiệm (Background Multitasking) bằng cơ chế giữ kết nối nền (Background Keep-Alive Task) và tự động đồng bộ làm mới dữ liệu khi mở lại app (Auto-Sync on Resume); Đồng thời cập nhật hệ thống thông báo hiển thị nổi bật **Tên của Project** (thay vì tên của conversation) trên cả biểu ngữ Toast Banner trong ứng dụng và thông báo đẩy hệ thống iOS (UNUserNotificationCenter).
- **Chi tiết kỹ thuật các file đã chỉnh sửa:**
  - `ios/App/App/AppDelegate.swift`:
    - **Cập nhật hiển thị Tên Project trong Thông Báo:**
      - Sửa `triggerConversationFinishedNotification(title:projectName:)`: Luôn ưu tiên hiển thị Tên Project (`📁 Dự Án: <tên project> 🎉` và tiêu đề thông báo iOS `📁 <tên project> 🎉`).
      - Bổ sung hàm `detectProjectName()` trong kịch bản DOM `watcherScriptSource`: Tự động nhận diện tên thư mục/dự án đang mở từ breadcrumbs và DOM container.
      - Chuyển tiếp tham số `projectName` qua `WKScriptMessageHandler` khi hội thoại hoàn tất.
    - **Cơ chế giữ kết nối nền (Background Keep-Alive Task):**
      - Thêm observer `UIApplication.didEnterBackgroundNotification`: Kích hoạt `UIBackgroundTaskIdentifier` (`UIApplication.shared.beginBackgroundTask`) ngay khi app chuyển vào chế độ đa nhiệm. Ngăn chặn iOS WebKit lập tức đóng băng tiến trình WebSocket và JavaScript, cho phép câu trả lời tiếp tục hoàn thành và báo chuông/gửi thông báo ngay cả khi tắt màn hình.
    - **Tự động đồng bộ và nạp dữ liệu mới khi mở lại app (Auto-Sync on Resume):**
      - Lắng nghe `UIApplication.willEnterForegroundNotification` và `UIApplication.didBecomeActiveNotification`.
      - Khi người dùng quay lại app sau khi chuyển đa nhiệm (thời gian nền >= 6 giây), hệ thống tự động reload tab đang mở và phát các sự kiện WebKit wake-up (`online`, `visibilitychange`, `focus`) để tải toàn bộ tin nhắn mới nhất từ máy chủ mà người dùng không cần phải bấm nút reload thủ công.
      - Tự động đánh thức WebKit khi chuyển đổi giữa các tab dự án (`switchWorkspace`).
    - **Tùy chọn cấu hình trong Cài Đặt:**
      - Thêm công tắc `"🔄 Tự Động Cập Nhật Khi Mở Lại App"` (lưu vào `UserDefaults` key `ag_autosync_enabled`, mặc định: ĐANG BẬT) trong `ModernSettingsMenuViewController`.
      - Cập nhật nút thử nghiệm thông báo để hiển thị chính xác tên project đang mở.
  - `src/components/SettingsModal.tsx`:
    - Bổ sung tùy chọn `"Tự Động Cập Nhật Khi Mở Lại App"` với icon `ArrowPathIcon`.
    - Cập nhật hành động thử nghiệm thông báo với tên project `antigravity-app`.
  - `src/version.ts`: Nâng cấp lên `Build 27` (`v1.0.0 (Build 27)`).
  - `ios/App/App.xcodeproj/project.pbxproj`: Đồng bộ `CURRENT_PROJECT_VERSION = 27`.
- **Lệnh hoàn tác mẫu:**
  ```bash
  git revert 51f5f18 --no-edit
  ```

---

## [v1.0.0] - Build 26 - 2026-11-16
- **Commit:** `40c4069`
- **GitHub Actions Run:** `#43892650873` (success)
- **Mục tiêu thay đổi tóm tắt:** Thiết kế lại toàn diện giao diện Menu trong ứng dụng (In-App Project & Settings Menu) theo chuẩn iOS 18 Bottom Sheet hiện đại với các thẻ chức năng bo tròn trực quan, bố cục lưới thao tác nhanh (Lùi trang, Tải lại, Tải về, Toàn màn hình), thanh điều khiển phóng to (Zoom Stepper -10%/+10%/100%), công tắc thông báo hội thoại (Notification Toggle Switch) và kiểm tra chuông báo tức thì; Đồng thời chuyển đổi và đồng bộ toàn bộ hệ thống icon của ứng dụng sang chuẩn **Heroicons** chính thức (`@heroicons/react`) trên tất cả các thành phần giao diện (`FloatingDock`, `SettingsModal`, `ManageWorkspacesModal`, `IPAManagerModal`).
- **Chi tiết kỹ thuật các file đã chỉnh sửa:**
  - `package.json` & `package-lock.json`: Cài đặt thư viện icon chuẩn `@heroicons/react`.
  - `src/components/SettingsModal.tsx`:
    - Thiết kế lại hoàn toàn giao diện menu trong hiện đại (Modern In-App Menu & Control Center) với hiệu ứng kính mờ (Liquid Glass / Frosted Backdrop), thẻ thông tin bo tròn 24px, phân khu rõ ràng.
    - Tích hợp lưới 4 thao tác nhanh (`ArrowLeftIcon`, `ArrowPathIcon`, `ArrowDownTrayIcon`, `QrCodeIcon`).
    - Bổ sung bộ điều khiển tỉ lệ cỡ chữ & phóng to (Zoom Stepper: `MagnifyingGlassMinusIcon`, `MagnifyingGlassPlusIcon`, nút reset chuẩn 100%).
    - Bổ sung công tắc bật/tắt nhận thông báo hoàn thành câu trả lời (`BellIcon`) và nút thử nghiệm chuông báo & rung (`SpeakerWaveIcon`).
    - Cấu hình tài khoản email Google mặc định (`EnvelopeIcon`), duy trì đa tab trong bộ nhớ RAM (`ShieldCheckIcon`), tự động toàn màn hình (`ArrowsPointingOutIcon`), rung phản hồi xúc giác (`DevicePhoneMobileIcon`).
    - Khu vực dọn dẹp bộ nhớ & đặt lại dữ liệu an toàn (`TrashIcon`).
  - `src/components/FloatingDock.tsx`:
    - Chuyển đổi 100% icon sang Heroicons (`ArrowLeftIcon`, `PlusIcon`, `AdjustmentsHorizontalIcon`, `ArrowDownTrayIcon`, `Cog6ToothIcon`, `Squares2X2Icon`, `ArrowsPointingOutIcon`, `ArrowsPointingInIcon`, `ChevronDownIcon`, `XMarkIcon`, `MagnifyingGlassPlusIcon`, `MagnifyingGlassMinusIcon`).
    - Bổ sung nút Settings (`Cog6ToothIcon`) trực tiếp trên thanh dock.
  - `src/components/ManageWorkspacesModal.tsx`:
    - Đồng bộ hệ thống icon sang Heroicons (`Squares2X2Icon`, `PencilSquareIcon`, `TrashIcon`, `CheckIcon`, `PlusIcon`, `XMarkIcon`, `ArrowTopRightOnSquareIcon`, `GlobeAltIcon`).
  - `src/components/IPAManagerModal.tsx`:
    - Đồng bộ hệ thống icon sang Heroicons (`ArrowDownTrayIcon`, `ShareIcon`, `ArrowTopRightOnSquareIcon`, `XMarkIcon`, `CheckCircleIcon`, `SparklesIcon`, `ArrowPathIcon`, `ClipboardDocumentIcon`, `FolderArrowDownIcon`, `LinkIcon`, `GlobeAltIcon`, `RocketLaunchIcon`).
  - `src/App.tsx`:
    - Kết nối `SettingsModal` với `onOpenIpaManager` và `onOpenScanner` để chuyển đổi mượt mà giữa các menu.
  - `ios/App/App/AppDelegate.swift`:
    - Thay thế hoàn toàn `UIAlertController` cũ bằng `ModernSettingsMenuViewController` - giao diện Menu Bottom Sheet chuẩn iOS 15/18 (`sheetPresentationController` với cornerRadius 28, detents medium/large).
    - Tạo `protocol ModernSettingsMenuDelegate` và mở rộng `MainViewController: ModernSettingsMenuDelegate`.
    - Thiết kế giao diện thẻ Inset Grouped với header gradient, thanh 4 thẻ thao tác nhanh, bộ điều khiển Stepper phóng to, công tắc `UISwitch` cho thông báo, quản lý tab dự án hiện tại, và dọn dẹp cache.
    - Bổ sung hỗ trợ thông điệp `openSettings` trong `WKScriptMessageHandler`.
  - `src/version.ts`: Nâng cấp lên `Build 26` (`v1.0.0 (Build 26)`).
  - `ios/App/App.xcodeproj/project.pbxproj`: Đồng bộ `CURRENT_PROJECT_VERSION = 26`.
- **Lệnh hoàn tác mẫu:**
  ```bash
  git revert 40c4069 --no-edit
  ```

---

## [v1.0.0] - Build 25 - 2026-11-16
- **Commit:** `d404377`
- **GitHub Actions Run:** `#43886580426` (success)
- **Mục tiêu thay đổi tóm tắt:** Bổ sung nút Back (`◀`) trên thanh Dock và bảng điều khiển cho phép quay lại trang trước 1 chạm hoặc nhấn giữ để xem danh sách lịch sử duyệt trang; Tích hợp hệ thống thông báo tự động (Notification & In-app Toast Banner) khi một hội thoại (Conversation) hoàn thành kết quả phản hồi với rung phản hồi xúc giác (Haptics), âm thanh chuông báo (System Chime), biểu ngữ động nhảy ra từ đỉnh màn hình, và thông báo đẩy cục bộ iOS (UNUserNotificationCenter) ngay cả khi khóa máy hoặc chuyển app.
- **Chi tiết kỹ thuật các file đã chỉnh sửa:**
  - `ios/App/App/AppDelegate.swift`:
    - Thêm `import UserNotifications` và `import AudioToolbox`.
    - Kế thừa giao thức `UNUserNotificationCenterDelegate`, tự động xin quyền thông báo khi khởi chạy ứng dụng (`application(_:didFinishLaunchingWithOptions:)`), hỗ trợ hiển thị banner và phát chuông ngay cả khi app đang mở ở tiền cảnh (`userNotificationCenter(_:willPresent:...)`).
    - Bổ sung nút Native Back (`chevron.backward`) vào `actionStackView` của Dock:
      - Chạm 1 lần (`handleGoBack`): Kích hoạt `activeWebView.goBack()` kèm phản hồi xúc giác rung nhẹ (`UIImpactFeedbackGenerator`).
      - Nhấn giữ (`handleBackLongPressed`): Mở Action Sheet hiển thị danh sách 6 trang lịch sử gần nhất từ `backForwardList.backList` để nhảy nhanh tới bất kỳ trang nào.
    - Tiêm kịch bản theo dõi DOM thông minh (`watcherScriptSource`) qua `WKUserScript` vào mọi `WKWebView`:
      - Liên tục giám sát trạng thái bận (`tasks running`, `thinking`, `generating`, `stopBtn`, `[aria-busy="true"]`).
      - Tự động nhận diện thời điểm hội thoại hoàn tất phản hồi (từ trạng thái bận chuyển sang rảnh rỗi sau khi xử lý xong ít nhất 2.5 giây) và gửi thông điệp `conversationFinished` về mã Swift native qua `WKScriptMessageHandler`.
    - Tạo `triggerConversationFinishedNotification(title:)`:
      - Rung phản hồi thành công (`UINotificationFeedbackGenerator(.success)`).
      - Phát chuông thông báo hệ thống iOS nhẹ nhàng (`AudioServicesPlaySystemSound(1025)`).
      - Hiển thị biểu ngữ nổi (`toastBannerView`) bo góc với hiệu ứng lò xo mượt mà ở đỉnh màn hình, tự động ẩn sau 4 giây hoặc chạm để tắt ngay.
      - Gửi thông báo hệ thống iOS qua `UNUserNotificationCenter` để người dùng không bỏ lỡ kết quả kể cả khi tắt màn hình hoặc đổi ứng dụng khác.
    - Cập nhật menu Cài Đặt (`handleSettingsTapped`):
      - Thêm nút `◀️ Quay lại trang trước`.
      - Thêm công tắc bật/tắt nhận thông báo (`🔔 Thông Báo Hoàn Thành: ĐANG BẬT / 🔕 ĐANG TẮT`), lưu tùy chọn vĩnh viễn vào `UserDefaults`.
      - Thêm nút `🎉 Thử nghiệm chuông & thông báo ngay` để người dùng kiểm tra âm thanh và biểu ngữ tức thì.
  - `src/components/FloatingDock.tsx`:
    - Bổ sung icon `ArrowLeft` từ `lucide-react`.
    - Thêm nút Back với hàm `handleBack()` tự động chuyển tiếp qua `window.webkit.messageHandlers.antigravityNative` hoặc `window.history.back()`.
  - `src/version.ts`: Nâng cấp lên `Build 25` (`v1.0.0 (Build 25)`).
  - `ios/App/App.xcodeproj/project.pbxproj`: Đồng bộ `CURRENT_PROJECT_VERSION = 25`.
- **Lệnh hoàn tác mẫu:**
  ```bash
  git revert d404377 --no-edit
  ```

---

## [v1.0.0] - Build 24 - 2026-11-16
- **Commit:** `e3220e3`
- **GitHub Actions Run:** `#43871765495` (success)
- **Mục tiêu thay đổi tóm tắt:** Nâng cấp toàn diện Trình Quản Lý Tải Về & Tệp (Safari-Style Download & File Manager): hỗ trợ tải IPA và tệp từ bất kỳ dự án / URL nào; tự động nhận diện và hiển thị hộp thoại xác nhận tải về chuẩn Safari ("Bạn có muốn tải về <tên file> không?"); lưu trữ tệp trong thư mục `Downloads/` hiển thị trực tiếp trong app Tệp (Files) của iOS; giao diện quản lý tệp trực quan với biểu tượng màu, kích thước, ngày tháng, xem nhanh (Quick Look) qua `QLPreviewController`, chia sẻ 1 chạm sang TrollStore / SideStore / AltStore để Sideload, đổi tên, vuốt xóa; hỗ trợ nhập liên kết tải tùy ý từ web hoặc clipboard và cập nhật trạng thái hoạt động trên Dock.
- **Chi tiết kỹ thuật các file đã chỉnh sửa:**
  - `ios/App/App/AppDelegate.swift`:
    - Thêm `import QuickLook` hỗ trợ xem trước tệp nội tuyến bằng `QLPreviewController`.
    - Tạo `struct DownloadItem: Codable`: Lưu thông tin tệp tải về (`id`, `url`, `filename`, `fileSize`, `downloadDate`, `isIpa`).
    - Tạo `class DownloadManager: NSObject, URLSessionDownloadDelegate`:
      - Quản lý tải ngầm nền nhiều tệp cùng lúc với `activeDownloads` và `URLSessionDownloadTask`.
      - Tự động tạo và quản lý thư mục `Documents/Downloads` (hiển thị trong app Tệp của iOS).
      - Quét toàn bộ thư mục `Downloads` và `Documents` để tự động lập danh sách tệp có sẵn trong máy.
      - Hỗ trợ đổi tên tệp, xóa từng tệp, xóa toàn bộ danh sách, hủy tiến trình tải đang chạy.
      - Phát thông báo tiến trình phần trăm (%) và dung lượng tải thời gian thực.
    - Tạo `class SafariDownloadManagerViewController`:
      - Thiết kế giao diện danh sách thẻ Inset Grouped chuẩn iOS.
      - Header gồm 3 nút hành động tiện ích: `+ Tải Tệp / IPA Từ Link Mới`, `🚀 Tải Antigravity IPA Mới Nhất`, `📂 Mở Trong Ứng Dụng Tệp (Files)`.
      - Phân mục Section 0: `ĐANG TẢI VỀ` (kèm thanh `UIProgressView` và nút hủy `X`).
      - Phân mục Section 1: `TỆP ĐÃ TẢI VỀ` (hiển thị icon phân loại màu, dung lượng, ngày tải, nút chia sẻ nhanh).
      - Tương tác chạm vào hàng:
        - Tệp `.ipa`: Mở Action Sheet gồm `🚀 Chia Sẻ Để Sideload (TrollStore / SideStore / AltStore / Tệp)`, `📂 Mở Trong Tệp`, `✏️ Đổi Tên Tệp`, `📋 Sao Chép Tên Tệp`, `🗑️ Xóa Tệp`.
        - Tệp khác (`.pdf`, `.zip`, `.png`,...): Mở Action Sheet với tùy chọn xem nhanh `👁️ Quick Look` qua `QLPreviewController`.
      - Hỗ trợ thao tác vuốt: Vuốt phải để Chia Sẻ, vuốt trái để Xóa tệp.
      - Nút `Dọn Dẹp` trên thanh tiêu đề để xóa toàn bộ tệp đã tải khi cần giải phóng dung lượng.
    - Cải tiến `isDownloadableUrl` và `WKNavigationDelegate`:
      - Tự động phát hiện mọi liên kết tải tệp (`.ipa`, `.zip`, `.deb`, `.pdf`, `.dmg`, `.pkg`, `/releases/download/`, `Content-Disposition: attachment`, `application/octet-stream`).
      - Hiển thị hộp thoại xác nhận tải về kinh điển của Safari: `"Bạn có muốn tải về \"<tên file>\" không?" [Hủy] [Tải Về]`.
      - Bấm Tải Về sẽ bắt đầu tải ngầm ngay lập tức mà không làm gián đoạn trang web.
    - Đồng bộ Dock Download Badge: Icon tải về trên Dock tự động đổi sang `arrow.down.circle.fill` màu xanh nổi bật khi có tiến trình tải đang chạy, và phục hồi khi tải xong.
  - `src/components/IPAManagerModal.tsx`:
    - Nâng cấp thành giao diện 2 Tab:
      - Tab 1: `📦 Bản Cài Ứng Dụng` (Tải bản dựng Antigravity Mobile IPA mới nhất từ GitHub Releases).
      - Tab 2: `🌐 Tải IPA Dự Án Khác`: Nhập hoặc dán URL bất kỳ từ clipboard, nhập tên file tùy chọn và bấm tải về bằng Safari Manager.
    - Thêm nút mở trực tiếp Trình quản lý tệp tải về (`openDownloadManager`).
  - `src/version.ts`: Nâng cấp lên `Build 24` (`v1.0.0 (Build 24)`).
  - `ios/App/App.xcodeproj/project.pbxproj`: Đồng bộ `CURRENT_PROJECT_VERSION = 24`.
- **Lệnh hoàn tác mẫu:**
  ```bash
  git revert e3220e3 --no-edit
  ```

---

## [v1.0.0] - Build 23 - 2026-11-16
- **Commit:** `2c55818`
- **GitHub Actions Run:** `#43866818969` (success)
- **Mục tiêu thay đổi tóm tắt:** Khắc phục triệt để lỗi hiển thị mã nhị phân ZIP/IPA dạng chữ thô (`PK... Payload/Runner.app/...`) khi bấm tải IPA; bổ sung cơ chế đánh chặn điều hướng tải tệp an toàn (Safe Download Interception) trên `WKNavigationDelegate` & `WKUIDelegate`; hỗ trợ tải ngầm nền thông qua `URLSessionDownloadTask` kèm thanh tiến trình trực quan, tự động kích hoạt bảng chia sẻ iOS (`UIActivityViewController`) cho TrollStore / SideStore / Files; đồng thời tích hợp thêm nút mở tải trực tiếp qua Safari và sao chép link cài đặt.
- **Chi tiết kỹ thuật các file đã chỉnh sửa:**
  - `ios/App/App/AppDelegate.swift`:
    - **Khắc phục triệt để lỗi WebKit hiển thị chữ nhị phân ZIP thô (`PK...`):**
      - Thêm hàm `isIpaDownloadUrl(_ url: URL?) -> Bool` nhận diện chính xác các liên kết tải file `.ipa`, `/releases/download/`, hoặc MIME type `application/octet-stream` / `application/x-itunes-ipa`.
      - Bổ sung `webView(_:decidePolicyFor:navigationAction:decisionHandler:)`: Tự động chặn (`decisionHandler(.cancel)`) khi có yêu cầu điều hướng tới URL file IPA và chuyển tiếp an toàn sang `handleIpaManagerTapped()`.
      - Bổ sung `webView(_:decidePolicyFor:navigationResponse:decisionHandler:)`: Chặn phản hồi nhị phân `.ipa` hoặc `application/octet-stream` từ server, ngăn chặn WebKit giải mã nhầm luồng zip thành văn bản hiển thị lên màn hình.
      - Cập nhật `webView(_:createWebViewWith:...)`: Kiểm tra URL của navigationAction trước khi tải, chặn tuyệt đối việc mở tệp nhị phân trong WKWebView.
      - Tự động phục hồi màn hình (`handleIpaManagerTapped()`): Nếu WKWebView đang bị kẹt ở màn hình chữ nhị phân `PK...`, hàm tự động nạp lại URL gốc của dự án (`https://antigravity.google.com`).
      - Bổ sung `WKScriptMessageHandler` (`antigravityNative`) kết nối hai chiều với giao diện Web: khi người dùng bấm tải trên Web Dock Modal, native app nhận lệnh và mở trình quản lý IPA ngay lập tức.
    - **Nâng cấp `IPAManagerViewController`:**
      - Thêm User-Agent chuẩn Safari Mobile vào `URLSessionDownloadTask` khi tải file từ GitHub, tránh bị GitHub từ chối.
      - Bổ sung nút "🌐 Mở Tải Bằng Trình Duyệt Safari" (`UIApplication.shared.open(directIpaUrl)`): Tận dụng trình quản lý tải file gốc của Safari trên iOS.
      - Bổ sung nút "📋 Sao Chép Link Tải Trực Tiếp" (`UIPasteboard.general.string`): Cho phép dán trực tiếp vào URL installer của TrollStore, SideStore hoặc AltStore.
      - Tự động hiển thị hộp thoại gợi ý chia sẻ ngay sau khi tải hoàn tất: Bấm "Chia Sẻ Ngay 🚀" kích hoạt `UIActivityViewController` chia sẻ file IPA cục bộ.
  - `src/components/IPAManagerModal.tsx`:
    - Thay thế thẻ `<a href download>` trực tiếp bằng cơ chế gọi an toàn: kiểm tra `window.webkit.messageHandlers.antigravityNative` để kích hoạt giao diện native, tránh cho WKWebView điều hướng vào luồng nhị phân.
    - Bổ sung các tùy chọn: Mở tải qua Safari, Chia sẻ link Sideload và Sao chép liên kết tải trực tiếp.
  - `src/version.ts`: Nâng cấp lên `Build 23` (`v1.0.0 (Build 23)`).
  - `ios/App/App.xcodeproj/project.pbxproj`: Đồng bộ `CURRENT_PROJECT_VERSION = 23`.
- **Lệnh hoàn tác mẫu:**
  ```bash
  git revert 2c55818 --no-edit
  ```

---

## [v1.0.0] - Build 22 - 2026-11-16
- **Commit:** `bd59980`
- **GitHub Actions Run:** `#43862404482` (success)
- **Mục tiêu thay đổi tóm tắt:** Bổ sung tính năng Quản lý & Tải bản cài IPA trực tiếp từ GitHub Releases tích hợp ngay trên Dock: cho phép tải file `AntigravityMobile.ipa`, hiển thị tiến trình tải trực quan, và mở bảng chia sẻ iOS (`UIActivityViewController`) để chuyển tiếp sang SideStore, TrollStore, AltStore, hoặc ứng dụng Tệp (Files) phục vụ Sideload trực tiếp trên iPhone.
- **Chi tiết kỹ thuật các file đã chỉnh sửa:**
  - `ios/App/App/AppDelegate.swift`:
    - Thêm nút quản lý IPA `ipaButton` (icon `arrow.down.circle`) vào `actionStackView` trên thanh Dock nổi, đồng thời bổ sung lối tắt trong menu Cài đặt (`gearshape`).
    - Tạo lớp `IPAManagerViewController` kế thừa `URLSessionDownloadDelegate`:
      - Tự động lấy thông tin bản phát hành mới nhất từ GitHub Releases API (`AntigravityMobile.ipa`, kích thước, ngày cập nhật).
      - Hiển thị thông tin phiên bản đang chạy và phiên bản mới nhất.
      - Tải file `.ipa` từ GitHub với thanh tiến trình `UIProgressView` và nhãn % dung lượng tải thời gian thực.
      - Tự động lưu trữ file vào thư mục `Documents` của ứng dụng.
      - Bấm nút "🚀 Chia Sẻ Để Sideload" kích hoạt `UIActivityViewController` chia sẻ file IPA sang **TrollStore**, **SideStore**, **AltStore**, **Tệp (Files)**, **AirDrop**,...
      - Bổ sung nút "🌐 Xem Trên GitHub Releases" và "🗑️ Xóa File IPA Đã Tải".
  - `ios/App/App/Info.plist`:
    - Bật `UIFileSharingEnabled = true` và `LSSupportsOpeningDocumentsInPlace = true` giúp thư mục Documents của Antigravity hiển thị trực tiếp trong ứng dụng Tệp (Files) của iOS.
  - `src/components/IPAManagerModal.tsx`: Tạo modal tải và chia sẻ IPA cho nền tảng Web / PWA.
  - `src/components/FloatingDock.tsx`: Thêm nút tải IPA với icon `Download` trên thanh Dock.
  - `src/App.tsx`: Tích hợp trạng thái mở `IPAManagerModal`.
  - `src/version.ts`: Nâng số hiệu bản dựng lên `Build 22` (`v1.0.0 (Build 22)`).
  - `ios/App/App.xcodeproj/project.pbxproj`: Đồng bộ `CURRENT_PROJECT_VERSION = 22`.
- **Lệnh hoàn tác mẫu:**
  ```bash
  git revert bd59980 --no-edit
  ```

---

## [v1.0.0] - Build 21 - 2026-11-16
- **Commit:** `f241c0b`
- **GitHub Actions Run:** `#43851406388` (success)
- **Mục tiêu thay đổi tóm tắt:** Khắc phục triệt để lỗi Google 403 Forbidden & không load được dữ liệu trong app; loại bỏ 100% hiện tượng viền vuông màu đen mờ trên Dock; bổ sung menu Cài đặt & Điều khiển phiên kết nối toàn diện với tính năng cập nhật URL, đăng nhập Google, xóa cache và xử lý lỗi 403 thông minh.
- **Chi tiết kỹ thuật các file đã chỉnh sửa:**
  - `ios/App/App/AppDelegate.swift`:
    - **Sửa lỗi Google 403 Forbidden & Dữ liệu không load:**
      - Cập nhật URL mặc định sang `https://antigravity.google.com` (thay thế URL session cũ đã hết hạn `3a713708-cef0-49ba-b842-af9504802f6a-v2`).
      - Bổ sung thuật toán tự động di chuyển (auto-migrate) trong `WorkspaceStore.getWorkspaces()`: tự động phát hiện và chuyển đổi các URL session cũ đã lưu trong `UserDefaults` sang link sạch, không để người dùng bị kẹt ở màn hình 403.
      - Gỡ bỏ hoàn toàn CSS rule và script can thiệp DOM trong `webView(_:didFinish:)` vốn đã vô tình ẩn toàn bộ phần tử gốc của Google Antigravity Remote.
      - Bổ sung `WKUIDelegate` với phương thức `createWebViewWith` giúp xử lý các điều hướng popup hoặc Google OAuth trực tiếp trong WebView mà không bị hủy ngang.
      - Bổ sung hàm `webView(_:decidePolicyFor:navigationResponse:)` trong `WKNavigationDelegate` tự động nhận diện phản hồi HTTP 403 và hiển thị banner thông báo thân thiện hướng dẫn người dùng quét mã mới hoặc đăng nhập lại Google.
      - Cập nhật nút Settings trên Dock thành icon bánh răng `gearshape` mở bảng điều khiển đa năng: Phóng to/thu nhỏ font chữ (70% - 220%), Cập nhật liên kết URL mới, Đổi tên tab, Đăng nhập tài khoản Google, Tải lại tab, Xóa tab, Xóa toàn bộ Cache & Đăng xuất.
      - Cải tiến `QRScannerViewController.handlePasteLink`: hiển thị hộp thoại xác nhận URL cho phép người dùng kiểm tra hoặc sửa link trước khi kết nối.
    - **Triệt tiêu 100% viền vuông màu đen mờ trên Dock:**
      - Tách Dock thành cấu trúc 2 lớp chuẩn UIKit:
        - `dockContainerView` (Lớp ngoài): Giữ bóng đổ `shadowColor`, cập nhật `shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: 24).cgPath` trong `viewDidLayoutSubviews()`, đảm bảo bóng đổ uốn lượn chính xác theo viền bo tròn 24pt, không còn vệt bóng vuông.
        - `dockEffectView` (Lớp trong): `clipsToBounds = true` khống chế tuyệt đối lớp nền mờ `_UIVisualEffectBackdropView` nằm trọn trong hình capsule bo tròn, triệt tiêu 100% hiện tượng 4 góc vuông mờ đen thừa thãi.
  - `src/services/workspaceStore.ts`: Đồng bộ `DEFAULT_WORKSPACE` sang `https://antigravity.google.com` và bổ sung auto-migrate cho Web/Capacitor.
  - `src/version.ts`: Tăng số hiệu bản dựng lên `Build 21` (`v1.0.0 (Build 21)`).
  - `ios/App/App.xcodeproj/project.pbxproj`: Đồng bộ `CURRENT_PROJECT_VERSION = 21`.
- **Lệnh hoàn tác mẫu:**
  ```bash
  git revert f241c0b --no-edit
  ```

---

## [v1.0.0] - Build 19 - 2026-11-16
- **Commit:** `12c6d1a`
- **Mục tiêu thay đổi tóm tắt:** Khôi phục layout Dock theo chuẩn Bản Dựng 13 (Build 13) kết hợp bo tròn mềm mại toàn diện (`cornerRadius: 24`, continuous curve); đồng thời bổ sung bộ App Icon Antigravity chính thức hỗ trợ trọn vẹn 3 chế độ Light / Dark / Tinted (Clear) của iOS 18 trên Xcode 16.
- **Chi tiết kỹ thuật các file đã chỉnh sửa:**
  - `ios/App/App/AppDelegate.swift`:
    - Khôi phục cấu trúc Dock capsule nổi căn giữa đáy màn hình theo Bản dựng 13 (`dockView.centerXAnchor`, `bottomAnchor = safeAreaLayoutGuide.bottomAnchor - 8`, `height: 48`).
    - Bo tròn các góc toàn diện: `dockView.layer.cornerRadius = 24`, `cornerCurve = .continuous`; các tab dự án bo tròn `cornerRadius: 17`; các nút hành động (`+`, `↻`, `aA`, `⤢`) bo tròn `cornerRadius: 15`.
    - Duy trì hỗ trợ Dark/Light mode tự động thích ứng qua `UIBlurEffect`, thanh cuộn ngang dự án không giới hạn, tính năng thu phóng Zoom giao diện (70% - 220%) và chế độ toàn màn hình.
  - `ios/App/App/Assets.xcassets/AppIcon.appiconset`:
    - Tạo mới `AppIcon-512@2x.png` (Light Mode): Biểu tượng Antigravity dải màu Google đa sắc rực rỡ trên nền sáng trang nhã kích thước chuẩn 1024x1024 px.
    - Tạo mới `AppIcon-Dark-512@2x.png` (Dark Mode): Nền tối cao cấp `#141416` kết hợp dải gradient phát quang neon nổi bật trên Home Screen iOS 18 Dark Mode.
    - Tạo mới `AppIcon-Tinted-512@2x.png` (Tinted / Clear Mode): Nền trong suốt (`RGBA 0,0,0,0`), biểu tượng monochrome thang độ xám chuẩn Apple HIG giúp iOS 18 tự động phủ màu sắc tint theo sở thích người dùng.
    - Cập nhật `Contents.json` hỗ trợ bộ lọc `"appearance": "luminosity"` (`dark` và `tinted`) cho Xcode 16.
  - `scripts/generate_app_icons.py`: Tạo script sinh trọn bộ 3 icon 1024x1024 với thuật toán siêu lấy mẫu (Lanczos supersampling) đảm bảo độ nét vector tối đa.
  - `public/logo.svg`: Cập nhật đồng bộ biểu tượng Antigravity Delta Ribbon Google.
  - `src/version.ts`: Tăng số hiệu bản dựng lên `Build 19` (`v1.0.0 (Build 19)`).
  - `ios/App/App.xcodeproj/project.pbxproj`: Đồng bộ `CURRENT_PROJECT_VERSION = 19`.
- **Lệnh hoàn tác mẫu:**
  ```bash
  git revert 12c6d1a --no-edit
  ```

---

## [v1.0.0] - Build 18 - 2026-11-16
- **Commit:** `74cfd12`
- **Mục tiêu thay đổi tóm tắt:** Tái thiết kế toàn diện Dock với kiến trúc **Separated Viewport (Zero-Overlap Guarantee)**: giải quyết triệt để lỗi dock che khuất ô nhập chat, nút gửi tin nhắn, mic và danh sách hội thoại; web container nằm hoàn toàn phía trên dock; dock Liquid Glass Dynamic Island chuẩn iOS thích ứng Dark/Light Mode; bổ sung cơ chế tự động ẩn dock khi mở bàn phím và viên nhộng phục hồi (`restorePill`) khi thu gọn/toàn màn hình.
- **Chi tiết kỹ thuật các file đã chỉnh sửa:**
  - `ios/App/App/AppDelegate.swift`:
    - **Kiến trúc Không-Giao-Thoa (Zero-Overlap Viewport):**
      - Thay đổi cơ chế neo giao diện: `containerView.bottomAnchor` được neo chặt chẽ vào mép trên của dock (`dockView.topAnchor, constant: -4`).
      - Nhờ đó, toàn bộ khung chat của Google Antigravity Remote, nút chọn mô hình Gemini, nút mic và mũi tên gửi tin nhắn `[->]` luôn nằm phía TRÊN dock một cách tự nhiên và tách bạch, tuyệt đối không bị dock đè lên bất kể đang ở màn hình nào.
    - **Thiết kế Dock Liquid Glass Dynamic Island (Build 18):**
      - Chiều cao chuẩn 42pt, bo tròn mềm mại liên tục (`cornerRadius: 21`), viền kính siêu mỏng (`0.65pt`), hiệu ứng làm mờ nền `UIBlurEffect` thích ứng động với Dark Mode / Light Mode.
      - Bố cục 2 phần khoa học: Phần bên trái là thanh cuộn ngang danh sách dự án với hiệu ứng tab phát sáng; phần bên phải là vạch ngăn thanh lịch và cụm nút thao tác: `+` (Quét QR / Thêm link), `↻` (Tải lại), `aA` (Cỡ chữ & Thu phóng 70%-220%), `⤢` (Toàn màn hình), `⌄` (Thu gọn).
    - **Tự Động Ẩn Khi Nhập Liệu (Keyboard Avoidance):**
      - Lắng nghe `UIResponder.keyboardWillShowNotification` và `keyboardWillHideNotification`.
      - Khi người dùng chạm vào ô chat để gõ phím, dock tự động ẩn êm dịu (`alpha = 0`) giúp bàn phím ảo hiển thị trọn vẹn, không vướng víu. Khi đóng bàn phím, dock tự động phục hồi.
    - **Chế Độ Thu Gọn & Toàn Màn Hình Linh Hoạt:**
      - Khi bấm `⌄` hoặc `⤢`, dock trượt xuống mép dưới và ẩn đi, web container tự động bung 100% diện tích màn hình.
      - Xuất hiện viên nhộng phục hồi Liquid Glass mini (`restorePill`) nhỏ gọn ở góc dưới với tiêu đề dự án hiện tại (`[ ⚡ Tên-dự-án ▴ ]`), hỗ trợ kéo thả tự do (`UIPanGestureRecognizer`) bám mép màn hình. Chạm vào viên nhộng để bung lại toàn bộ dock.
    - **Tối Ưu Header & Loại Bỏ Logo Dev Antigravity:**
      - Bổ sung bộ lọc CSS và `MutationObserver` nâng cao tự động nhận diện và ẩn triệt để phần tử logo `[A]` ở góc trên trái, đồng thời loại bỏ khoảng cách đệm trên cùng của header, giúp chip máy chủ `● DELL5770-DELL` có đầy đủ không gian hiển thị.
  - `src/version.ts`: Tăng số hiệu bản dựng lên `Build 18` (`v1.0.0 (Build 18)`).
  - `ios/App/App.xcodeproj/project.pbxproj`: Đồng bộ `CURRENT_PROJECT_VERSION = 18`.
- **Lệnh hoàn tác mẫu:**
  ```bash
  git revert 74cfd12 --no-edit
  ```

---

## [v1.0.0] - Build 16 - 2026-11-16
- **Commit:** `233f965`
- **Mục tiêu thay đổi tóm tắt:** Thiết kế lại toàn diện Float Dock thành **Dynamic Island Mini/Expanded Capsule 2.0**: mặc định thu gọn thành viên capsule mini góc phải (`[ ⚡ Tên dự án ▴ ]`), hỗ trợ kéo di chuyển tự do (Draggable Pan), chạm để bung mở toàn phần thanh chuyển tab và tự động thu gọn sau khi chọn; đệm cuộn an toàn `contentInset.bottom = 54` và sử dụng `MutationObserver` ẩn triệt để logo dev Antigravity góc trên.
- **Chi tiết kỹ thuật các file đã chỉnh sửa:**
  - `ios/App/App/AppDelegate.swift`:
    - Xây dựng cơ chế 2 trạng thái linh hoạt cho Dock:
      - **Thu gọn (Mini Pill Mode):** Nằm gọn gàng ở góc dưới phải màn hình (`height: 32pt`, `cornerRadius: 16`), giải phóng hoàn toàn 100% không gian ô gõ chat, phím mic và mũi tên gửi tin nhắn.
      - **Kéo thả tự do (Draggable Pan Gesture):** Tích hợp `UIPanGestureRecognizer`, cho phép người dùng kéo viên capsule mini đến bất kỳ vị trí mép trái/phải màn hình tuỳ ý.
      - **Bung mở mượt mà (Spring Animation Expanded Bar):** Chạm vào mini pill để bung mở toàn bộ danh sách tab dự án, các nút `+`, `↻`, `aA` (thu phóng), `⤢` (toàn màn hình), và `⌄` (thu gọn).
      - **Tự động thu gọn sau khi chuyển tab:** Sau khi chọn tab dự án mới, dock tự động đóng lại thành mini pill để người dùng lập tức có toàn màn hình làm việc.
    - Bổ sung đệm cuộn nội dung `webView.scrollView.contentInset.bottom = 54` và `scrollIndicatorInsets.bottom = 54` để không bao giờ có dòng chữ hay nút chức năng nào bị che khuất khi cuộn xuống cuối trang.
    - Cải tiến script dọn dẹp Header với `MutationObserver` liên tục theo dõi và ẩn icon dev logo Antigravity ở góc trên cùng bên trái.
  - `src/components/FloatingDock.tsx`: Đồng bộ 100% cơ chế Mini/Expanded Dynamic Island sang phiên bản Web (`isExpanded: false/true`), nút mini góc phải chuyển tab nhanh gọn.
  - `src/version.ts`: Tăng số hiệu bản dựng lên `Build 16` (`v1.0.0 (Build 16)`).
  - `ios/App/App.xcodeproj/project.pbxproj`: Đồng bộ `CURRENT_PROJECT_VERSION = 16`.
- **Lệnh hoàn tác mẫu:**
  ```bash
  git revert 233f965 --no-edit
  ```

---

## [v1.0.0] - Build 15 - 2026-11-16
- **Commit:** `878b10c`
- **Mục tiêu thay đổi tóm tắt:** Tối ưu hoá toàn diện giao diện hiển thị: hỗ trợ Dark/Light mode tự động cho Float Dock; hạ thấp sát mép đáy màn hình (36pt) để giải phóng vùng nhập tin nhắn; thêm công cụ điều chỉnh cỡ chữ & thu phóng trang (Zoom 70% - 200%); ghim sát header vào status bar và tự động ẩn logo dev phía trên để mở rộng không gian tối đa.
- **Chi tiết kỹ thuật các file đã chỉnh sửa:**
  - `ios/App/App/AppDelegate.swift`:
    - Hỗ trợ Dark/Light Mode thích ứng tự động cho Float Dock (`UIBlurEffect.systemThinMaterialLight / systemUltraThinMaterialDark`), cập nhật màu sắc động khi đổi theme qua `traitCollectionDidChange`.
    - Hạ thấp Floating Dock xuống sát viền dưới màn hình (`view.bottomAnchor, constant: -6`), giảm chiều cao xuống 36pt giúp giải phóng hoàn toàn vùng ô nhập chat phía dưới.
    - Bổ sung nút Cài Đặt cỡ chữ & thu phóng (`settingsButton`): hỗ trợ tăng/giảm cỡ chữ (+10% / -10%), đặt lại 100%, đồng bộ qua cả `WKWebView.pageZoom` và CSS `document.body.style.zoom`, lưu cấu hình vào `UserDefaults`.
    - Tối ưu vùng Header trên: thiết lập `contentInsetAdjustmentBehavior = .never` và ghim `containerView.topAnchor = view.safeAreaLayoutGuide.topAnchor` xóa bỏ khoảng trống thừa bên dưới status bar.
    - Tự động phát hiện và ẩn icon logo dev Antigravity ở góc trên bên trái (`left < 55 && top < 65`), giúp chip máy chủ `● DELL5770-DELL` và các nút thanh công cụ có thêm diện tích hiển thị.
  - `src/components/FloatingDock.tsx`: Bổ sung menu thu phóng nhanh (Zoom In / Out / Reset), hạ thấp đáy dock `bottom-[calc(2px+env(safe-area-inset-bottom,0px))]`, hỗ trợ giao diện sáng/tối linh hoạt.
  - `src/version.ts`: Tăng số hiệu bản dựng lên `Build 15` (`v1.0.0 (Build 15)`).
  - `ios/App/App.xcodeproj/project.pbxproj`: Đồng bộ `CURRENT_PROJECT_VERSION = 15`.
- **Lệnh hoàn tác mẫu:**
  ```bash
  git revert 878b10c --no-edit
  ```

---

## [v1.0.0] - Build 14 - 2026-11-16
- **Commit:** `859f981`
- **Mục tiêu thay đổi tóm tắt:** Tinh chỉnh hạ thấp vị trí thanh Floating Dock sát viền dưới màn hình và chuyển đổi sang phong cách **Liquid Glass Dynamic Island** với hiệu ứng kính mờ obsidian đa lớp, đường cong con nhộng liên tục (`cornerCurve = .continuous`), viền phản quang kim loại và tab dự án dạng viên thuốc bo tròn siêu êm ái.
- **Chi tiết kỹ thuật các file đã chỉnh sửa:**
  - `ios/App/App/AppDelegate.swift`:
    - Hạ thấp Floating Dock xuống sát cạnh dưới màn hình (`safeAreaLayoutGuide.bottomAnchor, constant: 0`), tối ưu hoá không gian hiển thị nội dung Google Antigravity Remote.
    - Cấu hình hình dáng Dynamic Island dạng viên thuốc chuẩn iOS: chiều cao 44pt, `layer.cornerRadius = 22`, kích hoạt đường cong liên tục `layer.cornerCurve = .continuous`.
    - Áp dụng hiệu ứng Liquid Glass Obsidian: `UIBlurEffect(style: .systemUltraThinMaterialDark)` kết hợp lớp phủ `rgba(10, 10, 15, 0.75)`, viền phản quang kính `borderWidth = 0.75` với màu `rgba(255, 255, 255, 0.18)`, bóng đổ mờ lan toả `shadowRadius = 18`.
    - Tab dự án: chuyển thành các viên thuốc bo tròn con nhộng `cornerRadius = 14`, tab active phát sáng màu Electric Blue rực rỡ, tab inactive sử dụng chất liệu kính khói mờ tinh tế.
    - Nút thao tác nhanh (+, ↻, ⤢): bo tròn mềm mại và đồng bộ phong cách kính mờ.
  - `src/components/FloatingDock.tsx`: Đồng bộ 100% phong cách Liquid Glass Dynamic Island sang phiên bản Web: `rounded-full`, vị trí `bottom-[calc(4px+env(safe-area-inset-bottom,0px))]`, hiệu ứng kính mờ `backdrop-blur-2xl bg-[#0a0a0f]/80` viền `border-white/20`.
  - `src/version.ts`: Tăng số hiệu bản dựng lên `Build 14` (`v1.0.0 (Build 14)`).
  - `ios/App/App.xcodeproj/project.pbxproj`: Đồng bộ `CURRENT_PROJECT_VERSION = 14`.
- **Lệnh hoàn tác mẫu:**
  ```bash
  git revert 859f981 --no-edit
  ```

---

## [v1.0.0] - Build 13 - 2026-11-16
- **Commit:** `46359a7`
- **Mục tiêu thay đổi tóm tắt:** Khắc phục triệt để lỗi biên dịch Swift trên CI (`UIButton.Configuration` và `JSONDecoder.decode from:`), tương thích 100% với toàn bộ phiên bản iOS và Xcode 16 trên macOS Sequoia; vận hành trơn tru Native Multi-Instance `WKWebView` Engine không còn lỗi Google 403 Forbidden và căn chỉnh hoàn hảo SafeAreaLayoutGuide.
- **Chi tiết kỹ thuật các file đã chỉnh sửa:**
  - `ios/App/App/AppDelegate.swift`:
    - Thay thế toàn bộ `UIButton.Configuration` (vốn chỉ hỗ trợ iOS 15+) sang chuẩn UIKit thông dụng (`setTitle`, `setTitleColor`, `titleLabel?.font`, `contentEdgeInsets`) tương thích hoàn toàn từ iOS 12 đến iOS 18+.
    - Sửa cú pháp giải mã `JSONDecoder().decode([RemoteWorkspace].self, from: data)` chuẩn Swift 5/6.
    - Duy trì kiến trúc Native `WKWebView` đa instance chạy ngầm trong bộ nhớ RAM, chia sẻ session cookie qua `WKWebsiteDataStore.default()` và Mobile Safari `customUserAgent` ngăn chặn hoàn toàn lỗi Google 403 Forbidden.
  - `src/version.ts`: Tăng số hiệu bản dựng lên `Build 13` (`v1.0.0 (Build 13)`).
  - `ios/App/App.xcodeproj/project.pbxproj`: Đồng bộ `CURRENT_PROJECT_VERSION = 13`.
- **Lệnh hoàn tác mẫu:**
  ```bash
  git revert 46359a7 --no-edit
  ```

---

## [v1.0.0] - Build 12 - 2026-11-16
- **Commit:** `6287b2d`
- **Mục tiêu thay đổi tóm tắt:** Khắc phục triệt để lỗi kết nối **Google 403 Forbidden** và lỗi giao diện bị đè lên tai thỏ (Status Bar/Dynamic Island) trên iPhone bằng cách nâng cấp lên **Native Multi-Instance `WKWebView` Engine** trực tiếp trong `AppDelegate.swift`, tích hợp quét QR Native AVFoundation 60fps và căn chỉnh AutoLayout `safeAreaLayoutGuide`.
- **Chi tiết kỹ thuật các file đã chỉnh sửa:**
  - `ios/App/App/AppDelegate.swift`: Triển khai kiến trúc Native Container trực tiếp bằng Swift & UIKit:
    - Mỗi dự án được quản lý bởi một đối tượng `WKWebView` độc lập cấp Top-Level Document (`Sec-Fetch-Dest: document`), hoàn toàn vượt qua cơ chế chặn `X-Frame-Options: SAMEORIGIN/DENY` và 403 của Google.
    - Chia sẻ cookie và phiên đăng nhập Google trên tất cả các tab qua `WKWebsiteDataStore.default()`.
    - Thiết lập `customUserAgent` chuẩn Mobile Safari (`Version/17.5 Mobile/15E148 Safari/604.1`) đảm bảo Google Accounts và Antigravity Remote xác thực mượt mà.
    - Cơ chế **Zero-Reload Keep-Alive**: Khi đổi tab dự án, chỉ thay đổi `isHidden = false/true`, chuyển đổi tức thì 0ms, không làm đứt kết nối WebSocket hay tải lại dữ liệu.
    - Thanh điều hướng nổi Native Glassmorphism (`UIVisualEffectView`) căn chỉnh chuẩn xác theo `safeAreaLayoutGuide.bottomAnchor`, không bao giờ đè lên Home Indicator.
    - Tích hợp trình quét mã QR Native bằng `AVCaptureSession` (AVFoundation) mượt mà 60fps, hỗ trợ nút dán link từ Clipboard và phản hồi rung `UIImpactFeedbackGenerator`.
  - `ios/App/App/Info.plist`: Bổ sung khoá cấp quyền Camera `NSCameraUsageDescription` phục vụ quét mã QR pairing.
  - `src/components/KeepAliveContainer.tsx`: Căn chỉnh vị trí các nút điều khiển top toolbar xuống dưới tai thỏ với `top-[calc(14px+env(safe-area-inset-top,24px))]`.
  - `src/components/FloatingDock.tsx`: Đệm an toàn phía dưới với `bottom-[calc(10px+env(safe-area-inset-bottom,0px))]`.
  - `src/version.ts`: Tăng số hiệu bản dựng lên `Build 12` (`v1.0.0 (Build 12)`).
  - `ios/App/App.xcodeproj/project.pbxproj`: Đồng bộ `CURRENT_PROJECT_VERSION = 12`.
- **Lệnh hoàn tác mẫu:**
  ```bash
  git revert 6287b2d --no-edit
  ```

---

## [v1.0.0] - Build 11 - 2026-11-16
- **Commit:** `9bfa618`
- **Mục tiêu thay đổi tóm tắt:** Chuyển đổi toàn diện dự án (Strategic Pivot) thành **Bộ Chứa Đa Dự Án Native Cho Google Antigravity Remote** trên iOS (.ipa); tích hợp Camera QR Scanner & Link Importer; áp dụng cơ chế Zero-Reload Keep-Alive Frame Engine duy trì đồng thời nhiều phiên dự án trong RAM không cần tải lại và không ngắt kết nối WebSocket/WebRTC; dọn sạch toàn bộ mã nguồn mô phỏng cũ.
- **Chi tiết kỹ thuật các file đã chỉnh sửa:**
  - `src/types/index.ts`: Tái cấu trúc hoàn toàn định nghĩa kiểu dữ liệu `RemoteWorkspace` và `AppSettings`.
  - `src/services/workspaceStore.ts`: Xây dựng module lưu trữ dữ liệu liên tục với `@capacitor/preferences`, bộ giải mã thông minh URL kết nối Google Remote trích xuất `sessionId` và `Email`.
  - `src/components/KeepAliveContainer.tsx`: Động cơ giữ phiên hoạt động trong bộ nhớ RAM, ẩn hiện bằng CSS state giúp chuyển đổi giữa các dự án tức thì 0ms, bảo toàn vị trí cuộn và trạng thái luồng chat WebSocket với Google Cloud.
  - `src/components/FloatingDock.tsx`: Thanh công cụ nổi chuẩn giao diện iOS Glassmorphism, chuyển đổi tab mượt mà, hỗ trợ thêm dự án mới, ẩn toàn màn hình và mở cài đặt.
  - `src/components/CameraQRScanner.tsx`: Máy quét mã QR trực tiếp qua camera sau của iPhone (`html5-qrcode`), hiệu ứng rung Haptics (`@capacitor/haptics`), tự động điền và ghép nối nhanh bằng clipboard.
  - `src/components/ManageWorkspacesModal.tsx`: Hộp thoại quản lý đa dự án, đổi tên phiên làm việc, xóa tab, mở tab ngoài Safari.
  - `src/components/SettingsModal.tsx`: Hộp thoại cấu hình email Google mặc định, kích hoạt Zero-Reload Keep-Alive, và rung phản hồi.
  - `src/App.tsx`: Tái lập trình file gốc ứng dụng thành bộ chứa đa dự án tối giản, tốc độ cao.
  - Dọn dẹp triệt để 14 tệp thành phần mô phỏng cũ không còn sử dụng (`ApprovalBanner`, `ArtifactModal`, `ChatCanvas`, `Header`, `InputArea`, `LiveRemoteModal`, `QRScannerModal`, `Sidebar`, `ThinkingBlock`, `ToolExecutionCard`, `WidgetPreviewModal`, `antigravityClient`, `storage`, `widgetBridge`).
  - `scripts/sync-ios.js`: Tối ưu hóa chu trình build: tăng version trước -> build web bundle -> sync native iOS.
  - `src/version.ts`: Tăng số hiệu bản dựng lên `Build 11` (`v1.0.0 (Build 11)`).
  - `ios/App/App.xcodeproj/project.pbxproj`: Đồng bộ `CURRENT_PROJECT_VERSION = 11`.
- **Lệnh hoàn tác mẫu:**
  ```bash
  git revert 9bfa618 --no-edit
  ```

---

## [v1.0.0] - Build 10 - 2026-11-16
- **Commit:** `25b4681`
- **Mục tiêu thay đổi tóm tắt:** Kích hoạt cơ chế Real-time Live Synchronization tự động đồng bộ tức thì các tin nhắn, khối tư duy (*thinking*), và công cụ (*tool execution*) giữa phiên làm việc Google Remote Control / Antigravity host và ứng dụng di động; bổ sung huy hiệu trạng thái `● Realtime Live` tại Header.
- **Chi tiết kỹ thuật các file đã chỉnh sửa:**
  - `src/App.tsx`: Tích hợp bộ lắng nghe `useEffect` đồng bộ thời gian thực chu kỳ 2 giây trực tiếp từ `transcript.jsonl` của phiên đang mở; tự động phát hiện tin nhắn mới gửi từ Google Remote web / desktop và cập nhật vào `currentSession`; tích hợp chu kỳ 8 giây tự động quét phát hiện các phiên chat mới.
  - `src/components/Header.tsx`: Bổ sung huy hiệu động `● Realtime Live` viền xanh ngọc báo hiệu trạng thái kết nối trực tiếp với Google Remote session.
  - `src/version.ts`: Tăng số hiệu bản dựng lên `Build 10` (`v1.0.0 (Build 10)`).
  - `ios/App/App.xcodeproj/project.pbxproj`: Đồng bộ `CURRENT_PROJECT_VERSION = 10`.
- **Lệnh hoàn tác mẫu:**
  ```bash
  git revert 25b4681 --no-edit
  ```

---

## [v1.0.0] - Build 9 - 2026-11-16
- **Commit:** `d5a0f7d`
- **Mục tiêu thay đổi tóm tắt:** Đồng bộ 100% tính năng phân loại hội thoại theo từng Project giữa Mobile (.ipa) và Windows (Web), giải quyết triệt để lỗi mất kết nối host trên native iOS qua bộ cấu hình Server URL động, hỗ trợ phân nhóm Accordion Project Folders, tìm kiếm hội thoại, và cấp phép Apple App Transport Security (ATS).
- **Chi tiết kỹ thuật các file đã chỉnh sửa:**
  - `src/services/storage.ts`: Xây dựng hàm `getServerBaseUrl()` tự động chuyển tiếp API call sang máy tính server (`http://192.168.1.4:5173` hoặc Tailscale) khi app chạy trong môi trường Native Capacitor iOS (`capacitor://` / `ionic://`); hỗ trợ lưu và lấy URL server từ Preferences.
  - `src/components/Sidebar.tsx`: Nâng cấp giao diện hiển thị hội thoại: hỗ trợ xem theo từng dự án hoặc xem toàn bộ gom nhóm trực quan theo từng Folder Dự án (Accordion Grouping) chuẩn Antigravity Windows; thêm thanh tìm kiếm hội thoại thời gian thực; thêm nút đồng bộ dữ liệu tức thì từ host.
  - `src/components/SettingsModal.tsx`: Tích hợp bảng cấu hình Host Server URL với các nút bấm nhanh 1 chạm (Wi-Fi, Tailscale, Localhost) và công cụ Ping Test đo độ trễ mạng trực tiếp từ điện thoại.
  - `src/components/Header.tsx`: Bổ sung tương tác chạm trực tiếp vào tên dự án ở giữa header để mở nhanh menu dự án/hội thoại.
  - `ios/App/App/Info.plist`: Cấp phép `NSAppTransportSecurity` (`NSAllowsArbitraryLoads`, `NSAllowsLocalNetworking`) cho phép app native iOS giao tiếp qua mạng LAN/Wi-Fi với PC host.
  - `capacitor.config.ts`: Kích hoạt `server.cleartext: true` cho Capacitor WebView.
  - `vite.config.ts`: Xử lý HTTP OPTIONS preflight request cho toàn bộ API cầu nối; kích hoạt `server.cors: true`.
  - `src/types/index.ts`: Bổ sung trường `projectName` vào giao diện `Session`.
  - `src/version.ts`: Tăng số hiệu bản dựng lên `Build 9` (`v1.0.0 (Build 9)`).
  - `ios/App/App.xcodeproj/project.pbxproj`: Đồng bộ `CURRENT_PROJECT_VERSION = 9`.
- **Lệnh hoàn tác mẫu:**
  ```bash
  git revert d5a0f7d --no-edit
  ```

---

## [v1.0.0] - Build 8 - 2026-11-16
- **Commit:** `4dbfd5b`
- **Mục tiêu thay đổi tóm tắt:** Khắc phục lỗi GitHub Actions `The configuration 'macos-14-arm64-us-x1' is not supported` bằng cách nâng cấp runner lên `macos-15`, tích hợp cấu hình shared scheme `App.xcscheme` chuẩn Xcode cho xcodebuild, và đồng bộ tự động `pod install`.
- **Chi tiết kỹ thuật các file đã chỉnh sửa:**
  - `.github/workflows/build-ipa.yml`: Chuyển đổi môi trường runner từ `macos-14` (đã bị GitHub khai tử) sang `macos-15` (macOS Sequoia ổn định nhất với Xcode 16 pre-installed); thêm lệnh `cd ios/App && pod install` đảm bảo CocoaPods native dependencies; thiết lập đích đến `generic/platform=iOS` cho xcodebuild archive.
  - `ios/App/App.xcodeproj/xcshareddata/xcschemes/App.xcscheme`: Tạo tệp cấu hình Scheme dùng chung cho Xcode và xcodebuild trên CI.
  - `src/version.ts`: Tăng số hiệu bản dựng lên `Build 8` (`v1.0.0 (Build 8)`).
  - `ios/App/App.xcodeproj/project.pbxproj`: Đồng bộ `CURRENT_PROJECT_VERSION = 8`.
- **Lệnh hoàn tác mẫu:**
  ```bash
  git revert 4dbfd5b --no-edit
  ```

---

## [v1.0.0] - Build 7 - 2026-11-16
- **Commit:** `46121fe`
- **Mục tiêu thay đổi tóm tắt:** Thiết lập quy trình tự động build file `.ipa` qua GitHub Actions tạo GitHub Release với link tải trực tiếp; bổ sung icon PWA và Web App Manifest cho trải nghiệm native tức thì trên Safari iOS.
- **Chi tiết kỹ thuật các file đã chỉnh sửa:**
  - `.github/workflows/build-ipa.yml`: Bổ sung quyền ghi (`permissions: contents: write`), tích hợp `softprops/action-gh-release@v2` tự động xuất bản gói `AntigravityMobile.ipa` lên GitHub Release và cấp link tải trực tiếp công khai cho iPhone.
  - `public/manifest.json`: Tạo file Web App Manifest chuẩn PWA (standalone mode, theme color, icons).
  - `public/logo.svg`: Tạo biểu tượng logo Antigravity vector sắc nét phục vụ icon app.
  - `index.html`: Khai báo `apple-touch-icon` và link tới `manifest.json`.
  - `src/version.ts`: Tăng số hiệu bản dựng lên `Build 7` (`v1.0.0 (Build 7)`).
  - `ios/App/App.xcodeproj/project.pbxproj`: Đồng bộ `CURRENT_PROJECT_VERSION = 7`.
- **Lệnh hoàn tác mẫu:**
  ```bash
  git revert 46121fe --no-edit
  ```

---

## [v1.0.0] - Build 6 - 2026-11-16
- **Commit:** `c0c55b2`
- **Mục tiêu thay đổi tóm tắt:** Khắc phục triệt để phản hồi tin nhắn giả định (mock canned response), kết nối phản hồi thông minh thời gian thực từ máy chủ (`/api/chat`), hỗ trợ thực thi trực tiếp lệnh terminal qua cú pháp `run <cmd>`, và phân loại tự động danh sách cuộc hội thoại theo từng Project thực tế trên máy tính host.
- **Chi tiết kỹ thuật các file đã chỉnh sửa:**
  - `vite.config.ts`: Bổ sung API `POST /api/chat` xử lý tin nhắn tương tác thực tế từ app mobile, trả lời thông minh dựa trên bối cảnh dự án đang mở và hỗ trợ thực thi lệnh dòng lệnh an toàn trên máy chủ (`run_command`); bổ sung hàm `getProjectList()` đọc danh sách dự án thật từ `~/.gemini/config/projects/`.
  - `src/services/antigravityClient.ts`: Loại bỏ hoàn toàn chuỗi văn bản mẫu cứng (`Tôi đã xử lý yêu cầu...`); chuyển hướng toàn bộ tin nhắn chat người dùng gọi qua `storage.sendChatMessage` gửi tới `/api/chat` trên máy chủ.
  - `src/services/storage.ts`: Thêm `fetchRealProjects()` lấy danh mục dự án thật từ host; cập nhật `fetchRealServerSessions(projectId)` lọc danh sách hội thoại theo từng dự án cụ thể; thêm `sendChatMessage(prompt, projectId, projectName)` gọi bridge API.
  - `src/components/Sidebar.tsx`: Cập nhật bộ chọn Project Dropdown hiển thị đầy đủ tên các dự án thật kèm số lượng hội thoại của từng dự án (badge đếm số session); chọn dự án sẽ lọc ngay các hội thoại thuộc dự án đó.
  - `src/App.tsx`: Nạp danh mục project thật khi khởi động app; truyền bối cảnh `activeProjectId` và `projectName` khi gửi tin nhắn chat; cập nhật danh sách hội thoại tương ứng khi chuyển đổi dự án.
  - `src/version.ts`: Tăng số hiệu bản dựng lên `Build 6` (`v1.0.0 (Build 6)`).
  - `ios/App/App.xcodeproj/project.pbxproj`: Đồng bộ `CURRENT_PROJECT_VERSION = 6`.
- **Lệnh hoàn tác mẫu:**
  ```bash
  git revert c0c55b2 --no-edit
  ```

---

## [v1.0.0] - Build 4 - 2026-11-16
- **Commit:** `d4d5d90`
- **Mục tiêu thay đổi tóm tắt:** Tích hợp cầu nối đồng bộ 100% dữ liệu thực tế từ Antigravity Brain trên máy chủ (`~/.gemini/antigravity/brain/`), hỗ trợ mở trực tiếp phiên Google Remote Control (`3a713708-cef0-49ba-b842-af9504802f6a-v2`) và nạp tự động toàn bộ 17 phiên chat thật cùng lịch sử tin nhắn thực tế.
- **Chi tiết kỹ thuật các file đã chỉnh sửa:**
  - `vite.config.ts`: Bổ sung Vite middleware plugin `antigravity-bridge-plugin` cung cấp 3 API: `/api/server-info`, `/api/real-sessions`, `/api/real-transcript/:id`.
  - `src/services/storage.ts`: Thêm hàm nạp phiên chat thật (`fetchRealServerSessions`) và transcript thật (`fetchRealTranscript`).
  - `src/components/LiveRemoteModal.tsx`: Modal điều khiển phiên Google Remote Control, mở link 1 chạm và đồng bộ máy chủ.
  - `src/components/Header.tsx`: Bổ sung nút truy cập nhanh "Remote Live" kết nối link Google Remote của người dùng.
  - `src/components/QRScannerModal.tsx`: Tự động phân tích link Google AccountChooser và trích xuất session ID `3a713708-cef0-49ba-b842-af9504802f6a-v2`.
  - `src/components/Sidebar.tsx`: Cập nhật menu hiển thị 17 phiên làm việc thực tế trên server.
  - `src/App.tsx`: Tự động đồng bộ tin nhắn thật, thinking thật, tool execution thật từ máy chủ server.
  - `src/version.ts`: Tăng phiên bản bản dựng lên `Build 4`.
  - `ios/App/App.xcodeproj/project.pbxproj`: Đồng bộ `CURRENT_PROJECT_VERSION = 4`.
- **Lệnh hoàn tác mẫu:**
  ```bash
  git revert HEAD --no-edit
  ```

---

## [v1.0.0] - Build 3 - 2026-11-16
- **Commit:** `025c0c0`
- **Mục tiêu thay đổi tóm tắt:** Chuyển đổi toàn diện sang giao diện sáng (Light Theme) tinh tế chuẩn Apple/ChatGPT, tăng kích thước font chữ (15px-16px) và độ tương phản cao giúp dễ đọc trên iPhone và máy tính.
- **Chi tiết kỹ thuật các file đã chỉnh sửa:**
  - `index.html`: Cập nhật class `light` và `theme-color: #ffffff`.
  - `src/index.css`: Nền trắng ngà `#f9fafb`, thanh cuộn sáng, tối ưu font chữ SF Pro Text sắc nét.
  - `src/components/Header.tsx`: Header trắng viền mỏng xám nhạt, độ tương phản cao.
  - `src/components/ChatCanvas.tsx`: Tăng font chữ lên 15px, dãn dòng 28px, chữ màu đen than `#111827` rõ nét.
  - `src/components/InputArea.tsx`: Khung nhập liệu nền sáng, cỡ chữ 16px chống tự động zoom trên Safari iOS.
  - `src/components/Sidebar.tsx`: Menu trượt nền trắng, hiển thị dự án và phiên chat to rõ.
  - `src/components/ThinkingBlock.tsx`: Khối suy nghĩ tông màu vàng ấm nhạt `amber-50`, chữ `amber-950`.
  - `src/components/ToolExecutionCard.tsx`: Thẻ terminal và diff code nền sáng, độ tương phản cao.
  - `src/components/ApprovalBanner.tsx`: Thẻ phê duyệt nổi bật viền đôi vàng cam, nút bấm to rõ ràng.
  - `src/components/SettingsModal.tsx`, `QRScannerModal.tsx`, `WidgetPreviewModal.tsx`, `ArtifactModal.tsx`: Đồng bộ tất cả modal sang theme sáng.
  - `src/version.ts`: Tăng phiên bản bản dựng lên `Build 3`.
  - `ios/App/App.xcodeproj/project.pbxproj`: Đồng bộ `CURRENT_PROJECT_VERSION = 3`.
- **Lệnh hoàn tác mẫu:**
  ```bash
  git revert HEAD --no-edit
  ```

---

## [v1.0.0] - Build 4 - 2026-11-16
- **Commit:** `d4d5d90`
- **Mục tiêu thay đổi tóm tắt:** Tích hợp cầu nối đồng bộ 100% dữ liệu thực tế từ Antigravity Brain trên máy chủ (`~/.gemini/antigravity/brain/`), hỗ trợ mở trực tiếp phiên Google Remote Control (`3a713708-cef0-49ba-b842-af9504802f6a-v2`) và nạp tự động toàn bộ 17 phiên chat thật cùng lịch sử tin nhắn thực tế.
- **Chi tiết kỹ thuật các file đã chỉnh sửa:**
  - `vite.config.ts`: Bổ sung Vite middleware plugin `antigravity-bridge-plugin` cung cấp 3 API: `/api/server-info`, `/api/real-sessions`, `/api/real-transcript/:id`.
  - `src/services/storage.ts`: Thêm hàm nạp phiên chat thật (`fetchRealServerSessions`) và transcript thật (`fetchRealTranscript`).
  - `src/components/LiveRemoteModal.tsx`: Modal điều khiển phiên Google Remote Control, mở link 1 chạm và đồng bộ máy chủ.
  - `src/components/Header.tsx`: Bổ sung nút truy cập nhanh "Remote Live" kết nối link Google Remote của người dùng.
  - `src/components/QRScannerModal.tsx`: Tự động phân tích link Google AccountChooser và trích xuất session ID `3a713708-cef0-49ba-b842-af9504802f6a-v2`.
  - `src/components/Sidebar.tsx`: Cập nhật menu hiển thị 17 phiên làm việc thực tế trên server.
  - `src/App.tsx`: Tự động đồng bộ tin nhắn thật, thinking thật, tool execution thật từ máy chủ server.
  - `src/version.ts`: Tăng phiên bản bản dựng lên `Build 4`.
  - `ios/App/App.xcodeproj/project.pbxproj`: Đồng bộ `CURRENT_PROJECT_VERSION = 4`.
- **Lệnh hoàn tác mẫu:**
  ```bash
  git revert HEAD --no-edit
  ```

---

## [v1.0.0] - Build 2 - 2026-11-16
- **Commit:** `4be59a2`
- **Mục tiêu thay đổi tóm tắt:** Khởi tạo kiến trúc dự án Antigravity Mobile (iOS/IPA), tích hợp Remote Control QR Code, Chat Canvas chuẩn ChatGPT/Claude, hệ thống phê duyệt lệnh (Tool Approval Banner), và Module WidgetKit iOS (Swift/SwiftUI).
- **Chi tiết kỹ thuật các file đã chỉnh sửa:**
  - `PROJECT_RULES.md`: Bộ quy chuẩn kỷ luật bắt buộc của dự án.
  - `package.json`, `vite.config.ts`, `tailwind.config.js`: Cấu hình nền tảng React + TypeScript + Tailwind CSS + Capacitor.
  - `src/version.ts`: Khởi tạo thông tin phiên bản giao diện `v1.0.0 (Build 2)`.
  - `src/types/index.ts`: Định nghĩa cấu trúc dữ liệu Host, Session, Message, ToolCall, Project.
  - `src/services/storage.ts`: Lưu trữ trạng thái ngoại tuyến bằng Capacitor Preferences.
  - `src/services/antigravityClient.ts`: Client kết nối WebSocket / Remote Control và bộ mô phỏng suy nghĩ & tool execution.
  - `src/services/widgetBridge.ts`: Kênh đồng bộ trạng thái máy chủ sang iOS App Group (`group.com.antigravity.mobile`).
  - `src/components/Header.tsx`: Header phong cách iOS với thông tin host và nút thao tác nhanh.
  - `src/components/Sidebar.tsx`: Menu trượt chọn dự án/phiên chat, gắn thẻ **UI Version Tag** theo Rule 3.
  - `src/components/ChatCanvas.tsx`: Khung chat thời gian thực với thinking accordion và avatar bot/user.
  - `src/components/ThinkingBlock.tsx`: Hộp suy nghĩ có thể thu gọn/mở rộng kiểu Claude & Gemini 2.0.
  - `src/components/ToolExecutionCard.tsx`: Thẻ hiển thị lệnh terminal, diff code và kết quả đầu ra.
  - `src/components/ApprovalBanner.tsx`: Thẻ phê duyệt thực thi lệnh trực quan (Proceed / Reject).
  - `src/components/InputArea.tsx`: Khung nhập liệu ChatGPT với Slash Command menu (`/`), Voice dictation, Attachments.
  - `src/components/QRScannerModal.tsx`: Trình quét mã QR Camera & tab kết nối thủ công.
  - `src/components/SettingsModal.tsx`: Quản lý cấu hình server, model AI, tool policy và đồng bộ widget.
  - `src/components/WidgetPreviewModal.tsx`: Mô phỏng trực quan Widget màn hình chính iOS (Small, Medium, Lock Screen).
  - `ios/App/AntigravityWidget/`: Mã nguồn native Swift/SwiftUI (`AntigravityWidget.swift`, `WidgetSharedData.swift`) hỗ trợ WidgetKit.
  - `scripts/bump-build.js` & `scripts/sync-ios.js`: Tự động tăng build number và đồng bộ mã nguồn sang native iOS.
  - `.github/workflows/build-ipa.yml`: Workflow tự động biên dịch file `.ipa` trên macOS runner cho Sideloading.
- **Lệnh hoàn tác mẫu:**
  ```bash
  git revert 4be59a2 --no-edit
  ```
