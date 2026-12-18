#!/usr/bin/env bash

# Git SHA-1 to SHA-256 Repository Converter
# Usage: ./convert-to-sha256.sh <path-to-repo> [new-repo-name]

set -e  # Exit on error

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Check if repo path provided
if [ -z "$1" ]; then
    echo -e "${RED}Error: Please provide the path to your Git repository${NC}"
    echo "Usage: $0 <path-to-repo> [new-repo-name]"
    exit 1
fi

REPO_PATH="$1"
REPO_NAME=$(basename "$REPO_PATH")
NEW_REPO_NAME="${2:-${REPO_NAME}-sha256}"
EXPORT_FILE="/tmp/git-export-$$.dat"

# Check if directory exists and is a git repo
if [ ! -d "$REPO_PATH" ]; then
    echo -e "${RED}Error: Directory '$REPO_PATH' does not exist${NC}"
    exit 1
fi

if [ ! -d "$REPO_PATH/.git" ]; then
    echo -e "${RED}Error: '$REPO_PATH' is not a Git repository${NC}"
    exit 1
fi

# Check current hash algorithm
cd "$REPO_PATH"
CURRENT_HASH=$(git rev-parse --show-object-format 2>/dev/null || echo "sha1")

if [ "$CURRENT_HASH" = "sha256" ]; then
    echo -e "${YELLOW}Repository is already using SHA-256${NC}"
    exit 0
fi

echo -e "${GREEN}Converting '$REPO_NAME' from SHA-1 to SHA-256...${NC}"
echo ""

# Get current branch
CURRENT_BRANCH=$(git rev-parse --abbrev-ref HEAD)
echo "Current branch: $CURRENT_BRANCH"

# Get remote URL if it exists
REMOTE_URL=$(git remote get-url origin 2>/dev/null || echo "")
if [ -n "$REMOTE_URL" ]; then
    echo "Remote URL: $REMOTE_URL"
fi

echo ""
echo -e "${YELLOW}Step 1: Exporting repository history...${NC}"
git fast-export --all --signed-tags=strip > "$EXPORT_FILE"

# Go to parent directory
cd ..

# Check if new repo directory already exists
if [ -d "$NEW_REPO_NAME" ]; then
    echo -e "${RED}Error: Directory '$NEW_REPO_NAME' already exists${NC}"
    echo "Please remove it or choose a different name"
    rm "$EXPORT_FILE"
    exit 1
fi

echo -e "${YELLOW}Step 2: Creating new SHA-256 repository...${NC}"
mkdir "$NEW_REPO_NAME"
cd "$NEW_REPO_NAME"
git init --object-format=sha256

echo -e "${YELLOW}Step 3: Importing history...${NC}"
git fast-import < "$EXPORT_FILE"

echo -e "${YELLOW}Step 4: Checking out branch '$CURRENT_BRANCH'...${NC}"
git checkout "$CURRENT_BRANCH" 2>/dev/null || git checkout -b "$CURRENT_BRANCH"

# Add remote if it existed
if [ -n "$REMOTE_URL" ]; then
    echo -e "${YELLOW}Step 5: Adding remote 'origin'...${NC}"
    git remote add origin "$REMOTE_URL"
fi

# Verify conversion
NEW_HASH=$(git rev-parse --show-object-format)
echo ""
echo -e "${GREEN}✓ Conversion complete!${NC}"
echo ""
echo "New repository: $NEW_REPO_NAME"
echo "Hash algorithm: $NEW_HASH"
echo ""

# Cleanup
rm "$EXPORT_FILE"

echo -e "${YELLOW}Next steps:${NC}"
echo "1. Review the new repository: cd $NEW_REPO_NAME"
echo "2. Verify everything looks correct"
if [ -n "$REMOTE_URL" ]; then
    echo "3. Push to remote: git push -u origin $CURRENT_BRANCH"
    echo "4. Push all branches: git push --all"
    echo "5. Push tags: git push --tags"
fi
echo ""
echo -e "${YELLOW}Note: All commit hashes have changed. Collaborators should re-clone.${NC}"
