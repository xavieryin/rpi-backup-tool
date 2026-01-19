#!/bin/bash

# ==========================================
# Raspberry Pi Backup & Shrink Tool (Offline Docker Version)
# ==========================================

# --- 設定 ---
DOCKER_IMAGE="rpi-backup-tool:latest"
CONTAINER_NAME="rpi-backup-runner"
PISHRINK_URL="https://raw.githubusercontent.com/Drewsif/PiShrink/master/pishrink.sh"

# 初始化變數
START_TOTAL=$(date +%s)
TIME_BACKUP=0
TIME_SHRINK=0
SKIP_BACKUP=false
SKIP_EXPAND=false 

# 輔助函式：格式化時間
format_time() {
    local T=$1
    local M=$((T / 60))
    local S=$((T % 60))
    printf "%d分 %d秒" $M $S
}

# 輔助函式：顯示說明
show_help() {
    echo "使用方式: $(basename $0) [選項]"
    echo ""
    echo "功能：備份 RPi SD 卡，利用封裝好的 Docker Image 進行離線縮小與 XZ 壓縮。"
    echo ""
    echo "選項:"
    echo "  -f <檔案>    使用現有的 .img 檔案 (跳過 SD 卡備份)。"
    echo "  -s           跳過自動展開 (Safe Mode, 推薦 Ubuntu 使用)。"
    echo "  -h, --help   顯示說明。"
    echo ""
    exit 0
}

# ------------------------------------------
# 1. 參數解析
# ------------------------------------------
if [[ "$1" == "--help" ]]; then show_help; fi

while getopts ":f:sh" opt; do
  case $opt in
    f)
      INPUT_FILE="$OPTARG"
      if [ ! -f "$INPUT_FILE" ]; then
          echo "❌ 錯誤：找不到檔案: $INPUT_FILE"
          exit 1
      fi
      SKIP_BACKUP=true
      ;;
    s)
      SKIP_EXPAND=true
      ;;
    h)
      show_help
      ;;
    \?)
      echo "❌ 無效選項: -$OPTARG" >&2; exit 1 ;;
  esac
done

# 檢查 Docker 服務
if ! docker info > /dev/null 2>&1; then
    echo "❌ Error: Docker Desktop 未執行。"
    exit 1
fi

echo "=========================================="
echo "   RPi Backup Tool (Offline Docker Ver)   "
echo "=========================================="

# ------------------------------------------
# 2. 檢查/建置 Docker Image (關鍵步驟)
# ------------------------------------------
if [[ "$(docker images -q $DOCKER_IMAGE 2> /dev/null)" == "" ]]; then
    echo "⚠️  未偵測到專用 Image，正在進行首次建置 (需連網)..."
    echo "------------------------------------------"
    
    # 建立暫時 Dockerfile
    cat <<EOF > Dockerfile.temp
FROM ubuntu:22.04
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && \
    apt-get install -y parted udev xz-utils curl && \
    curl -L $PISHRINK_URL -o /usr/local/bin/pishrink.sh && \
    chmod +x /usr/local/bin/pishrink.sh && \
    apt-get clean && \
    rm -rf /var/lib/apt/lists/*
WORKDIR /workdir
EOF

    # 執行 Build
    docker build -t $DOCKER_IMAGE -f Dockerfile.temp .
    
    # 清理與檢查結果
    if [ $? -eq 0 ]; then
        echo "✅ Docker Image 建置成功！(日後執行無需網路)"
        rm Dockerfile.temp
    else
        echo "❌ Docker Image 建置失敗，請檢查網路。"
        rm Dockerfile.temp
        exit 1
    fi
else
    echo "✅ 偵測到 Docker Image ($DOCKER_IMAGE)，準備執行。"
fi

# ------------------------------------------
# 3. 備份階段
# ------------------------------------------
if [ "$SKIP_BACKUP" = true ]; then
    echo "📂 模式：使用現有檔案"
    ABS_PATH=$(cd "$(dirname "$INPUT_FILE")"; pwd)
    FILENAME=$(basename "$INPUT_FILE")
    IMAGE_NAME="$FILENAME"
    WORK_DIR="$ABS_PATH"
    BASENAME="${FILENAME%.*}"
    SHRUNK_IMAGE_NAME="${BASENAME}_shrunk.img"
else
    TIMESTAMP=$(date +%Y%m%d_%H%M%S)
    IMAGE_NAME="rpi_backup_${TIMESTAMP}.img"
    SHRUNK_IMAGE_NAME="rpi_backup_${TIMESTAMP}_shrunk.img"
    WORK_DIR="$(pwd)"

    echo "------------------------------------------"
    echo "正在列出實體磁碟 (Physical Disks)..."
    diskutil list physical
    echo ""
    read -p "請輸入 SD 卡磁碟編號 (例如 disk4): " DISK_ID

    if [[ "$DISK_ID" == "disk0" || "$DISK_ID" == "disk3" ]]; then
        echo "❌ 錯誤：禁止選擇系統相關磁碟。"
        exit 1
    fi
    if [ ! -e "/dev/$DISK_ID" ]; then
        echo "❌ 錯誤：找不到裝置 /dev/$DISK_ID"
        exit 1
    fi

    RDISK_DEV="/dev/r$DISK_ID"
    
    echo "正在卸載 $DISK_ID ..."
    diskutil unmountDisk /dev/$DISK_ID > /dev/null

    echo "🚀 [階段 1] 備份 SD 卡..."
    START_BACKUP=$(date +%s)
    sudo dd if=$RDISK_DEV of=$IMAGE_NAME bs=4m status=progress
    if [ $? -ne 0 ]; then echo "❌ 備份失敗"; exit 1; fi
    
    TIME_BACKUP=$(( $(date +%s) - START_BACKUP ))
    echo "✅ 備份完成 ($(format_time $TIME_BACKUP))"
fi

# ------------------------------------------
# 4. Docker 執行處理
# ------------------------------------------
# 準備參數
PISHRINK_ARGS=""
if [ "$SKIP_EXPAND" = true ]; then
    echo "⚠️  啟用 Safe Mode (-s): 不會設定自動展開。"
    PISHRINK_ARGS="-s"
fi

echo "------------------------------------------"
echo "🐳 [階段 2 & 3] 啟動容器縮小與壓縮..."

START_PROCESS=$(date +%s)

# 清理可能殘留的舊容器
docker rm -f $CONTAINER_NAME > /dev/null 2>&1

# 執行容器
# 注意：這裡直接呼叫 Image 內的 pishrink.sh，不需掛載 script
docker run --name $CONTAINER_NAME \
    --privileged=true --rm \
    -v "$WORK_DIR:/workdir" \
    $DOCKER_IMAGE \
    /bin/bash -c "echo '>>> 執行 PiShrink...' && \
    /usr/local/bin/pishrink.sh $PISHRINK_ARGS /workdir/$IMAGE_NAME /workdir/$SHRUNK_IMAGE_NAME && \
    echo '>>> 執行 XZ 極限壓縮...' && \
    xz -z -v -T0 /workdir/$SHRUNK_IMAGE_NAME"

TIME_PROCESS=$(( $(date +%s) - START_PROCESS ))

# ------------------------------------------
# 5. 結尾
# ------------------------------------------
FINAL_FILE="${WORK_DIR}/${SHRUNK_IMAGE_NAME}.xz"

if [ "$SKIP_BACKUP" = false ] && [ -f "$IMAGE_NAME" ]; then
    echo "------------------------------------------"
    read -p "❓ 刪除原始大檔 ($IMAGE_NAME)? [y/N]: " DEL_RAW
    if [[ "$DEL_RAW" =~ ^[Yy]$ ]]; then
        rm $IMAGE_NAME
        echo "🗑 已刪除。"
    fi
fi

TIME_TOTAL=$(( $(date +%s) - START_TOTAL ))

echo ""
echo "=========================================="
echo "           📊 執行報告 (Summary)          "
echo "=========================================="
[ "$SKIP_BACKUP" = false ] && echo " ⏱  SD卡備份耗時 : $(format_time $TIME_BACKUP)"
echo " ⏱  縮小與壓縮耗時 : $(format_time $TIME_PROCESS)"
echo " 🏁 總共執行時間   : $(format_time $TIME_TOTAL)"
echo "=========================================="
echo "🎉 檔案產出: $FINAL_FILE"
[ "$SKIP_EXPAND" = true ] && echo "⚠️  (Safe Mode) 請記得手動執行 resize2fs。"