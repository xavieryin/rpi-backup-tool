# Raspberry Pi Backup & Shrink Tool for macOS (High Compression)

這是一個專為 macOS 使用者設計的自動化腳本。它能將 Raspberry Pi 的 MicroSD 卡備份，利用 Docker 自動縮小檔案大小、加入「自動展開」功能，並使用 **XZ** 演算法進行高壓縮率封裝。

## 功能特點

1. **高速備份**：使用 `/dev/rdisk` 模式加速讀取。
2. **自動縮小 (Shrink)**：移除分區中的空白區塊。
3. **自動展開 (Auto-Expand)**：燒錄到新卡並首次開機時，自動擴展分區填滿整張卡片。
4. **XZ 極限壓縮**：
   - 使用多核心 (`-T0`) 進行 `xz` 壓縮。
   - 產出檔案 (`.img.xz`) 比傳統 zip/gz 更小，適合封存。
   - **Raspberry Pi Imager** 原生支援直接燒錄 `.xz` 檔案。

## 前置需求

1. **macOS** 電腦。
2. **Docker Desktop** (必須安裝並執行中)。

## 使用方法

1. 下載此專案檔案。
2. 開啟終端機，進入資料夾。
3. 給予權限：

   ```bash
   chmod +x backup.sh
