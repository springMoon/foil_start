#!/bin/bash
#cp /foil/oss/equation_fix_spacing.py /foil/parser/backend/mineru/post_process/equation_fix_spacing.py
#cp /foil/oss/paddleocr_postprocess.py /foil/parser/backend/mineru/post_process/paddleocr_postprocess.py
#cp /foil/oss/api.py /foil/parser/entry/api.py
#cp /foil/oss/mineru_client.py /foil/parser/backend/mineru/mineru_client.py
#cp /foil/oss/start_vllm_serve.sh /foil/scripts/start_vllm_serve.sh
# 固定三个实例的配置（其中general有两个服务）
# 调整资源分配规则 DEVICE_ID是卡号，从0开始，一张卡就是0，两张卡分别是0和1，GPU_MEMORY是分配内存的百分比，一张卡的分配百分比加起来不要超过0.9。
WORKER_ID1="layout_001"
DEVICE_ID1="0"
GPU_MEMORY1="0.2"
MODEL_NAME1="MU2.5-VLM"
API_PORT1="8001"
VLLM_PORT1="9001"
RUN_MODE1="layout"

WORKER_ID2="recognition"
DEVICE_ID2="0"
GPU_MEMORY2="0.25"
MODEL_NAME2="PaddleOCR-VL"
API_PORT2="8003"
VLLM_PORT2="9003"
RUN_MODE2="recognition"

WORKER_ID3="general_001"
DEVICE_ID3="0"
GPU_MEMORY3="0.4"
MODEL_NAME3="PaddleOCR-VL"
API_PORT3="8005"
VLLM_PORT3="9005"
RUN_MODE3="general"

## WORKER_ID4="general_002"
## # 卡号从0开始
## DEVICE_ID4="0"
## GPU_MEMORY4="0.5"
## MODEL_NAME4="PaddleOCR-VL"
## API_PORT4="8007"
## VLLM_PORT4="9007"
## RUN_MODE4="general"

# 函数：启动单个实例（后台运行）
start_instance() {
    local worker_id=$1
    local device_id=$2
    local gpu_memory=$3
    local model_name=$4
    local api_port=$5
    local vllm_port=$6
    local run_mode=$7

    echo "=========================================="
    echo "启动实例: $worker_id"
    echo "  API 端口: $api_port, vLLM 端口: $vllm_port"
    echo "  GPU: $device_id, 显存比例: $gpu_memory, 模型: $model_name"
    echo "=========================================="

	#超时时间-单位秒
	export INFERENCE_TIMEOUT=900
	export HTTP_TIMEOUT=900
    export CUDA_VISIBLE_DEVICES="$device_id"
    export VLLM_PORT="$vllm_port"
    export GPU_MEMORY_UTILIZATION="$gpu_memory"
    export PORT="$api_port"
    export WORKER_ID="$worker_id"
    export MODEL_NAME="$model_name"
    export RUN_MODE="$run_mode"
    export VLLM_SERVER_URL="http://localhost:${vllm_port}"
	
    # 启动 vLLM（后台）
    echo "启动 vLLM 服务 (端口 $vllm_port)..."
    ./scripts/start_vllm_serve.sh &
    local vllm_pid=$!

    # 等待 vLLM 就绪
    echo "等待 vLLM 服务就绪..."
    local max_wait=300
    local waited=0
    while [ $waited -lt $max_wait ]; do
        if ! kill -0 $vllm_pid 2>/dev/null; then
            echo "错误: vLLM 进程已退出"
            wait $vllm_pid
            return 1
        fi
        if (echo >/dev/tcp/localhost/$vllm_port) >/dev/null 2>&1; then
            echo "vLLM 服务已就绪"
            break
        fi
        sleep 2
        waited=$((waited + 2))
        echo "等待中... ($waited/$max_wait 秒)"
    done
    if [ $waited -ge $max_wait ]; then
        echo "错误: 等待 vLLM 服务超时"
        kill $vllm_pid 2>/dev/null
        return 1
    fi

    # 启动 API 服务（后台）
    echo "启动 API 服务 (端口 $api_port)..."
    python3 -m parser.entry.api --host 0.0.0.0 --port $api_port &
    local api_pid=$!
    echo "实例 $worker_id 已启动 (vLLM PID: $vllm_pid, API PID: $api_pid)"
    echo ""
}

echo "===== 启动三个 Parser 实例（后台） ====="

start_instance "$WORKER_ID1" "$DEVICE_ID1" "$GPU_MEMORY1" "$MODEL_NAME1" "$API_PORT1" "$VLLM_PORT1" "$RUN_MODE1"
start_instance "$WORKER_ID2" "$DEVICE_ID2" "$GPU_MEMORY2" "$MODEL_NAME2" "$API_PORT2" "$VLLM_PORT2" "$RUN_MODE2"
start_instance "$WORKER_ID3" "$DEVICE_ID3" "$GPU_MEMORY3" "$MODEL_NAME3" "$API_PORT3" "$VLLM_PORT3" "$RUN_MODE3"
#此复制命令是为了增加general节点
#cp /foil/oss/config2.yaml /foil/config.yaml
#start_instance "$WORKER_ID4" "$DEVICE_ID4" "$GPU_MEMORY4" "$MODEL_NAME4" "$API_PORT4" "$VLLM_PORT4" "$RUN_MODE4"

echo "所有实例已启动完毕"

# 启动 Nginx（前台运行，保持容器活跃）
echo "启动 Nginx 反向代理，监听端口 9045..."
nginx -g "daemon off;"
