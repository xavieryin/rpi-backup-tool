#!/bin/bash

# ==========================================
# Raspberry Pi Backup & Shrink Tool for macOS
# (Features: Auto-Shrink, XZ Compression, Timer, Resume from File)
# ==========================================

# 初始化計時器
START_TOTAL=$(date +%s)
TIME_BACKUP=0
TIME_SHRINK=0
TIME_COMPRESS=0

PISHRINK_URL="https://raw.githubusercontent.com/Drewsif/PiShrink/master/pishrink.sh"
INPUT_FILE=""
SKIP_BACKUP=false

# 輔助函式：格式化時間
format_time() {
    local T=$1
    local M=$((T / 60))
    local S=$((T % 60))
    printf "%d分 %d秒" $M $S
}

# ------------------------------------------
# 1. 參數解析 (-f 支援)
# ------------------------------------------
while getopts ":f:" opt; do
  case $opt in
    f)
      INPUT_FILE="$OPTARG"
      if [ ! -f "$INPUT_FILE" ]; then
          echo "❌ 錯誤：找不到指定的檔案: $INPUT_FILE"
          exit 1
      fi
      SKIP_BACKUP=true
      ;;
    \?)
      echo "無效的選項: -$OPTARG" >&2
      exit 1
      ;;
  esac
done

# 檢查 Docker
if ! docker info > /dev/null 2>&1; then
    echo "❌ Error: Docker Desktop 未執行。"
    echo "   請先啟動 Docker Desktop 後再試一次。"
    exit 1
fi

echo "=========================================="
echo "   RPi MicroSD Backup Tool (XZ + Timer)   "
echo "=========================================="

# ------------------------------------------
# 2. 備份階段 (或是跳過)
# ------------------------------------------
if [ "$SKIP_BACKUP" = true ]; then
    echo "📂 模式：使用現有檔案 (跳過 SD 卡讀取)"
    echo "   來源檔案: $INPUT_FILE"
    
    # 處理檔案路徑 (取得絕對路徑與檔名，以便 Docker 掛載)
    # 這裡假設使用者可能輸入相對路徑，轉為絕對路徑
    ABS_PATH=$(cd "$(dirname "$INPUT_FILE")"; pwd)
    FILENAME=$(basename "$INPUT_FILE")
    
    IMAGE_NAME="$FILENAME"
    WORK_DIR="$ABS_PATH"
    
    # 產生輸出的檔名 (去除副檔名後加上 _shrunk)
    BASENAME="${FILENAME%.*}"
    SHRUNK_IMAGE_NAME="${BASENAME}_shrunk.img"
    
    echo "   輸出預備: $SHRUNK_IMAGE_NAME"
    echo "------------------------------------------"
    
else
    # --- 標準模式：從 SD 卡備份 ---
    TIMESTAMP=$(date +%Y%m%d_%H%M%S)
    IMAGE_NAME="rpi_backup_${TIMESTAMP}.img"
    SHRUNK_IMAGE_NAME="rpi_backup_${TIMESTAMP}_shrunk.img"
    WORK_DIR="$(pwd)"

    echo "正在列出實體磁碟 (Physical Disks)..."
    echo "⚠️  注意：請小心分辨，不要選到您的系統碟 (通常是 disk0)"
    echo ""

    diskutil list physical

    echo ""
    echo "------------------------------------------"
    read -p "請輸入 SD 卡的磁碟編號 (例如 disk4): " DISK_ID

    if [[ "$DISK_ID" == "disk0" ]]; then
        echo "❌ 危險：disk0 是您的 macOS 系統硬碟，腳本已中止。"
        exit 1
    fi
    if [[ "$DISK_ID" == "disk3" ]]; then
        echo "❌ 警告：disk3 看起來是 APFS 系統容器，這不是 SD 卡。"
        exit 1
    fi
    if [ ! -e "/dev/$DISK_ID" ]; then
        echo "❌ 錯誤：找不到裝置 /dev/$DISK_ID"
        exit 1
    fi

    DISK_DEV="/dev/$DISK_ID"
    RDISK_DEV="/dev/r$DISK_ID"

    echo ""
    echo "準備從 $DISK_DEV 備份..."
    echo "目標暫存檔: $IMAGE_NAME"
    echo "正在卸載磁碟以進行存取..."

    diskutil unmountDisk $DISK_DEV
    if [ $? -ne 0 ]; then
        echo "❌ 無法卸載磁碟，請關閉相關程式。"
        exit 1
    fi

    echo "🚀 [階段 1] 製作原始備份 (需輸入 sudo 密碼)..."
    START_BACKUP=$(date +%s)
    
    sudo dd if=$RDISK_DEV of=$IMAGE_NAME bs=4M status=progress
    
    if [ $? -ne 0 ]; then
        echo "❌ 備份失敗。"
        exit 1
    fi
    
    END_BACKUP=$(date +%s)
    TIME_BACKUP=$((END_BACKUP - START_BACKUP))
    echo "✅ 原始備份完成 (耗時: $(format_time $TIME_BACKUP))"
fi

# ------------------------------------------
# 3. 下載工具
# ------------------------------------------
echo "------------------------------------------"
echo "⬇️  準備 PiShrink 腳本..."
# 如果目前目錄沒有 pishrink.sh 才下載
if [ ! -f "pishrink.sh" ]; then
    curl -s -L $PISHRINK_URL -o pishrink.sh
    chmod +x pishrink.sh
else 
    echo "   (使用快取版本)"
fi

# ------------------------------------------
# 4. Docker 執行 (Shrink + XZ)
# ------------------------------------------
echo "------------------------------------------"
echo "🐳 啟動 Docker 處理..."
echo "   工作目錄: $WORK_DIR"

START_PROCESS=$(date +%s)

# 我們將縮小與壓縮分開計時，雖然都在同一個 Docker session 中
# 為了計時準確，這裡使用 Docker 內部的 echo 來標記，
# 但外部 bash 很難精準拆分這兩段的實際秒數，
# 所以我們將兩者合併執行，最後統計總處理時間。

docker run --privileged=true --rm \
    -v "$WORK_DIR:/workdir" \
    -v "$(pwd)/pishrink.sh:/pishrink.sh" \
    ubuntu:22.04 \
    /bin/bash -c "chmod +x /pishrink.sh && \
    apt-get update -qq && \
    apt-get install -y -qq parted udev xz-utils > /dev/null && \
    echo '>>> [階段 2] 執行 PiShrink (縮小分區)...' && \
    /pishrink.sh /workdir/$IMAGE_NAME /workdir/$SHRUNK_IMAGE_NAME && \
    echo '>>> [階段 3] 執行 XZ 極限壓縮 (多核心)...' && \
    xz -z -v -T0 /workdir/$SHRUNK_IMAGE_NAME"

END_PROCESS=$(date +%s)
TIME_PROCESS=$((END_PROCESS - START_PROCESS))

# 清理
rm -f pishrink.sh

# ------------------------------------------
# 5. 結尾處理與時間統計
# ------------------------------------------
FINAL_FILE="${WORK_DIR}/${SHRUNK_IMAGE_NAME}.xz"

# 只有在「不是」讀取現有檔案模式下，才詢問是否刪除原始檔
if [ "$SKIP_BACKUP" = false ] && [ -f "$IMAGE_NAME" ]; then
    echo "------------------------------------------"
    read -p "❓ 是否刪除原始未壓縮的大檔 ($IMAGE_NAME)? [y/N]: " DEL_RAW
    if [[ "$DEL_RAW" =~ ^[Yy]$ ]]; then
        rm $IMAGE_NAME
        echo "🗑 已刪除原始檔。"
    fi
fi

END_TOTAL=$(date +%s)
TIME_TOTAL=$((END_TOTAL - START_TOTAL))

echo ""
echo "=========================================="
echo "           📊 執行報告 (Summary)          "
echo "=========================================="
if [ "$SKIP_BACKUP" = false ]; then
    echo " ⏱  備份 SD 卡耗時 : $(format_time $TIME_BACKUP)"
fi
echo " ⏱  縮小與壓縮耗時 : $(format_time $TIME_PROCESS)"
echo " -----------------------------------------"
echo " 🏁 總共執行時間   : $(format_time $TIME_TOTAL)"
echo "=========================================="
echo "🎉 檔案產出: $FINAL_FILE"
echo "✅ 請使用 RPi Imager 燒錄此檔案。"