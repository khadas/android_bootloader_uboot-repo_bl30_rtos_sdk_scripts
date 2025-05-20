#!/bin/bash
#
# Copyright (c) 2021-2022 Amlogic, Inc. All rights reserved.
#
# SPDX-License-Identifier: MIT
#

source /etc/profile.d/TOOLSENV.sh

export PATH=/opt/cmake-3.18.4-Linux-x86_64/bin/:$PATH
export PATH=/proj/coverity/cov-analysis/bin/:$PATH
export LM_LICENSE_FILE=/mnt/fileroot/jenkins/Xplorer_key.txt:$LM_LICENSE_FILE
export PATH=/opt/xtensa/XtDevTools/install/tools/RG-2018.9-linux/XtensaTools/bin:$PATH
export XTENSA_SYSTEM=/opt/xtensa/XtDevTools/install/builds/RG-2018.9-linux/Amlogic_v0/config
export XTENSA_CORE=Amlogic_v0

if [ -z "$PROJECT_NAME" ]; then
	echo "PROJECT_NAME is not defined!!"
	exit 1
fi

MANIFEST_BRANCH="projects/$PROJECT_NAME"
WORK_DIR=$PWD/$PROJECT_NAME
OUTPUT_DIR=$WORK_DIR/output

REPO_PY=$WORK_DIR/.repo/repo/repo
MANIFEST="$OUTPUT_DIR/manifest.xml"
LAST_MANIFEST="$OUTPUT_DIR/last_manifest.xml"
DIFF_MANIFEST="$OUTPUT_DIR/diff_manifest.xml"
LAST_BUILD_FAILURE="$OUTPUT_DIR/.last_build_failure"

GERRIT_SERVER="scgit.amlogic.com"
GERRIT_PORT="29418"
GERRIT_QUERY_RESULT="$OUTPUT_DIR/topic_changes.txt"

echo "PROJECT_NAME: $PROJECT_NAME"
[[ -n "$MANUAL_GERRIT_TOPIC" ]] && echo "MANUAL_GERRIT_TOPIC: $MANUAL_GERRIT_TOPIC"
[[ -n "$SUBMIT_TYPE" ]] && echo "SUBMIT_TYPE: $SUBMIT_TYPE"
echo "WORK_DIR: $WORK_DIR"

[ "$CLEAN_WORK_DIR" = "yes" ] && rm -rf $WORK_DIR

if [ ! -d "$WORK_DIR" ]; then
	echo -e "\n======== Downloading source code ========"
	mkdir -p $WORK_DIR
	mkdir -p $OUTPUT_DIR
	cd $WORK_DIR
	repo init -u ssh://${GERRIT_SERVER}:${GERRIT_PORT}/rtos_sdk -b ${MANIFEST_BRANCH} --repo-url=git://${GERRIT_SERVER}/tools/repo.git --no-repo-verify
else
	echo -e "\n======== Syncing source code ========"
	cd $WORK_DIR
	$REPO_PY forall -c 'git reset --hard @{u}'
	$REPO_PY manifest -r -o $LAST_MANIFEST
fi

$REPO_PY sync -cq -j8 --prune
[ "$?" -ne 0 ] && cd - && rm -rf $WORK_DIR && echo "Sync error! Will do fresh download next time" && exit 1
$REPO_PY start --all $PROJECT_NAME
$REPO_PY forall -c 'git reset --hard @{u}'
$REPO_PY manifest -r -o $MANIFEST
echo -e "======== Done ========\n"

if [ -f $LAST_MANIFEST ] && [ -f $MANIFEST ]; then
	comm -23 <(sort $LAST_MANIFEST) <(sort $MANIFEST) > $DIFF_MANIFEST

	if [ -s $DIFF_MANIFEST ]; then
		echo "======== Recent Changes ========"

		while IFS= read -r line
		do
			keyline=`echo "$line" | grep 'name=.* path='`

			for keyword in $keyline; do
				[[ $keyword == path=* ]] && repo_path=`echo ${keyword#*path=} | sed 's/\"//g'`
				[[ $keyword == name=* ]] && repo_name=`echo ${keyword#*name=} | sed 's/\"//g'`
				[[ $keyword == revision=* ]] && repo_version=`echo ${keyword#*revision=} | sed 's/\"//g'`
			done

			if [ -d "$repo_path" ]; then
				pushd $repo_path > /dev/null
				echo -e "\nProject $repo_name"
				git log $repo_version..HEAD
				popd > /dev/null
			fi
		done < $DIFF_MANIFEST
		echo -e "================\n"
	else
		echo -e "======== Nothing changed since last build ========\n"
		[[ "$SUBMIT_TYPE" == "daily" || "$SUBMIT_TYPE" == "release" ]] && [ -z "$MANUAL_GERRIT_TOPIC" ] && exit 0
	fi
fi

source scripts/gerrit_review.sh
# Cherry pick patches
source scripts/cherry_pick.sh
[ "$?" -ne 0 ] && [[ "$SUBMIT_TYPE" == "patch" ]] && gerrit_review_for_gerrit_topic FAIL && exit 1
[[ "$SUBMIT_TYPE" == "patch" ]] && gerrit_review_for_gerrit_topic Start

# Generate Jenkins trigger
JENKINS_TRIGGER="$OUTPUT_DIR/jenkins_trigger.txt"
[[ "$SUBMIT_TYPE" == "daily" || "$SUBMIT_TYPE" == "patch" ]] && source scripts/gen_jenkins_trigger.sh

source scripts/build_all.sh
[ "$?" -ne 0 ] && [[ "$SUBMIT_TYPE" == "patch" ]] && gerrit_review_for_gerrit_topic FAIL && exit 1
[[ "$SUBMIT_TYPE" == "patch" ]] && gerrit_review_for_gerrit_topic SUCCESS

exit 0
