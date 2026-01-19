# Raspberry Pi Backup & Shrink Tool (Offline Docker Version)

這是一個專為 macOS 使用者設計的自動化備份工具。它解決了 macOS 無法處理 Linux ext4 檔案系統的問題，並將環境封裝於 Docker Image 中，實現**可攜**與**離線執行**。

## ✨ 主要功能

1. **自動化環境建置**：首次執行會自動建立 Docker Image (內含 `pishrink`、`parted`、`xz` 等工具)，之後即可**離線使用**。
2. **高速備份**：自動掛載 `/dev/rdisk` 並使用 `bs=4m` 優化讀取速度。
3. **智慧縮小**：自動移除映像檔中的空白區塊。
4. **XZ 極限壓縮**：支援多核心 (`-T0`) 高壓縮率封裝。
5. **雙模式支援**：
    * **預設模式**：適用於 Raspbian，首次開機自動展開分區。
    * **安全模式 (-s)**：適用於 Ubuntu/Kali，跳過修改開機檔，確保開機相容性。

## 📋 前置需求

1. **macOS** 電腦。
2. **Docker Desktop** (必須安裝並執行中)。

## 🚀 使用方法

### 1. 初次設定

將 `backup.sh` 下載至資料夾，並給予執行權限：

```bash
chmod +x backup.sh
```

### 2. 完整備份 (從 SD 卡)

插入 SD 卡並執行。**第一次執行時需要網路**以建立 Docker Image，之後皆可離線使用。

```bash
./backup.sh
```

### 3. 安全模式 (推薦 Ubuntu 使用)

若您的系統是 Ubuntu Server 22.04 LTS 等非官方 Raspbian，強烈建議加上 `-s`，避免 PiShrink 修改開機設定導致無法開機。

```bash
./backup.sh -s
```

### 4. 處理現有檔案 (Resume)

若您已有備份好的 `.img` 檔，只想進行縮小與壓縮：

```bash
./backup.sh -f my_backup.img
```

---

## 🛠 進階說明

### Docker Image 管理

* 腳本會建立一個名為 `rpi-backup-tool:latest` 的映像檔。
* 執行時容器固定名稱為 `rpi-backup-runner`，執行結束後會自動清除容器 (Image 會保留)。
* 若想更新 PiShrink 或重置環境，請手動刪除 Image，下次執行腳本時就會自動重建：

    ```bash
    docker rmi rpi-backup-tool:latest
    ```

### 手動擴展分區 (針對 -s 模式)

使用安全模式燒錄後，開機請執行以下指令取回完整空間：

```bash
# Ubuntu
sudo resize2fs /dev/mmcblk0p2

# Raspbian (如果沒自動展開)
sudo raspi-config  # 選擇 Advanced Options -> Expand Filesystem
```

---

## ⚠️ 故障排除

* **無法開機？**
    先嘗試燒錄未壓縮的原始檔。若原始檔可開機，請改用 `./backup.sh -s` 重新製作壓縮檔。
* **Docker 錯誤？**
    確保 Docker Desktop 狀態為 "Running"。
