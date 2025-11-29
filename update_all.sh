#!/bin/bash

# Parse the mods.json file
MODS_JSON="mods.json"

# Check if jq is installed
if ! command -v jq &> /dev/null; then
    echo "Error: jq is required but not installed. Please install jq to continue."
    exit 1
fi

# Check if mods.json exists
if [ ! -f "$MODS_JSON" ]; then
    echo "Error: $MODS_JSON not found."
    exit 1
fi

# Function to process a repository (leaf node) - runs in subshell for true parallel execution
process_repository() {
    local target_dir=$1
    local remote=$2
    local branch=$3
    
    (
        echo "[$(date +%H:%M:%S)] Processing ${target_dir}..."
        
        if [ -d "$target_dir" ]; then
            # Directory exists, update the repository
            echo "[$(date +%H:%M:%S)]   Directory exists, updating ${target_dir}..."
            
            # Check if it's a git repository
            if [ -d "$target_dir/.git" ]; then
                # Use git -C to run commands in the directory without cd
                git -C "$target_dir" fetch origin
                git -C "$target_dir" checkout "$branch" 2>/dev/null || git -C "$target_dir" checkout -b "$branch" "origin/$branch"
                git -C "$target_dir" pull origin "$branch"
                echo "[$(date +%H:%M:%S)]   Updated ${target_dir}"
            else
                echo "[$(date +%H:%M:%S)]   Warning: ${target_dir} exists but is not a git repository. Skipping..."
            fi
        else
            # Directory doesn't exist, clone the repository
            echo "[$(date +%H:%M:%S)]   Directory doesn't exist, cloning ${target_dir}..."
            mkdir -p "$(dirname "$target_dir")"
            git clone -b "$branch" "$remote" "$target_dir"
            if [ $? -eq 0 ]; then
                echo "[$(date +%H:%M:%S)]   Cloned ${target_dir}"
            else
                echo "[$(date +%H:%M:%S)]   Error: Failed to clone ${target_dir}"
            fi
        fi
    )
}

# Recursive function to process a node in the JSON tree
process_node() {
    local path_prefix=$1
    local node_json=$2
    
    local node_name=$(echo "$node_json" | jq -r '.name')
    
    # Build the current path, handling root case
    if [ -z "$path_prefix" ]; then
        local current_path="$node_name"
    else
        local current_path="${path_prefix}/${node_name}"
    fi
    
    # Check if this node has a remote and branch (it's a repository)
    local remote=$(echo "$node_json" | jq -r '.remote // empty')
    local branch=$(echo "$node_json" | jq -r '.branch // empty')
    
    if [ -n "$remote" ] && [ -n "$branch" ]; then
        # This is a leaf node (repository) - process in background
        process_repository "$current_path" "$remote" "$branch" &
    else
        # This is a directory node, check if it has nested items
        local has_nested=$(echo "$node_json" | jq -r 'has("nested")')
        
        if [ "$has_nested" = "true" ]; then
            # Process all nested items recursively
            local nested_items=$(echo "$node_json" | jq -r '.nested[] | @json')
            
            while IFS= read -r nested_json; do
                process_node "$current_path" "$nested_json"
            done <<< "$nested_items"
        fi
    fi
}

# Get the root node and start processing
ROOT_NODE=$(jq '.' "$MODS_JSON")

# Start recursive processing from the root (all jobs will start in background)
process_node "" "$ROOT_NODE"

# Wait for all background jobs to complete
echo "Waiting for all background jobs to finish processing..."
wait

echo "All repositories processed!"