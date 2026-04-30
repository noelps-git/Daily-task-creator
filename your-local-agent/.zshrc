# your-local-agent aliases
alias local-ai-start='llama-server -m ~/models/Qwen_Qwen3-8B-Q4_K_M.gguf --port 8080 -ngl 99 -c 4096 > ~/.local-ai/server.log 2>&1 & echo Starting... && sleep 5 && aider --openai-api-base http://localhost:8080/api/v1 --openai-api-key local --model openai/local'
alias local-ai-stop='pkill -f llama-server && echo Server stopped.'
alias local-ai-status='curl -s http://localhost:8080/health'
alias local-ai-info='echo Model: Qwen_Qwen3-8B-Q4_K_M.gguf && echo Server: http://localhost:8080'
