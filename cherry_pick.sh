#!/bin/bash
#
# Copyright (c) 2021-2022 Amlogic, Inc. All rights reserved.
#
# SPDX-License-Identifier: MIT
#

get_repo_path() {
	repo_path=""
	for keyword in $keyline; do
		if [[ $keyword == $pattern* ]]; then
			repo_path=`echo ${keyword#*${pattern}} | sed 's/\"//g'`
			break;
		fi
	done
}

get_repo_branch() {
	repo_branch=""
	for keyword in $keyline; do
		if [[ $keyword == $pattern* ]]; then
			repo_branch=`echo ${keyword#*dest-branch=} | sed -n 's/.*"\([^"]*\)".*/\1/p'` && break
		fi
	done
}

cherry_pick() {
	if [ -d "$repo_path" ]; then
		pushd $repo_path > /dev/null
		if [ "$repo_branch" != "$patch_branch" ]; then
			echo -e "The patch:${GERRIT_REFSPEC} mismatch $patch_branch != ${repo_branch},continue next!"
			popd > /dev/null
			return 1
		fi
		git fetch ssh://${GERRIT_SERVER}:${GERRIT_PORT}/${GERRIT_PROJECT} ${GERRIT_REFSPEC}
		git cherry-pick FETCH_HEAD
		if [ "$?" -ne 0 ]; then
			git status
			git log -1
			echo -e "\n${FUNCNAME[0]}: Failed to apply patch!\n"
			popd > /dev/null
			return 2
		else
			popd > /dev/null
			return 0
		fi
	else
		echo -e "\n${FUNCNAME[0]}: No such directory! $repo_path\n"
		return 2
	fi
}

apply_patch_by_gerrit_topic() {
	ssh -p $GERRIT_PORT $GERRIT_SERVER gerrit query --format=JSON --current-patch-set status:open topic:{$MANUAL_GERRIT_TOPIC} > $GERRIT_QUERY_RESULT
	GERRIT_PROJECTS=$(jq -r '.project // empty' $GERRIT_QUERY_RESULT)
	GERRIT_REFSPECS=$(jq -r '.currentPatchSet.ref // empty' $GERRIT_QUERY_RESULT)
	GERRIT_BRANCHES=$(jq -r '.branch // empty' $GERRIT_QUERY_RESULT)

	echo -e "======== Manually applying Gerrit Topic: $MANUAL_GERRIT_TOPIC ========"
	i=1
	patch_apply_count=0
	changed_repositories=""
	for GERRIT_PROJECT in $GERRIT_PROJECTS; do
		echo -e "Applying patch $i on Project $GERRIT_PROJECT"
		GERRIT_REFSPEC=$(echo $GERRIT_REFSPECS | awk "{print \$$i}")
		patch_branch=$(echo $GERRIT_BRANCHES | awk "{print \$$i}")
		keyline=`grep "name=\"$GERRIT_PROJECT\"" $MANIFEST`
		[ -z "$keyline" ] &&  echo -e "The patch:${GERRIT_REFSPEC} not belong to ${PROJECT_NAME},continue next!" && i=$((i+1)) && continue

		pattern="path="
		get_repo_path
		pattern="dest-branch="
		get_repo_branch
		cherry_pick
		patch_status=$?
		i=$((i+1))
		if (($patch_status == 1)); then
			continue
		elif (($patch_status == 0)); then
			patch_apply_count=$((patch_apply_count+1))
			changed_repositories="$GERRIT_PROJECT#$changed_repositories"
			continue
		else
			#apply patch failed
			return  255
		fi
	done
	echo -e "========Applied $patch_apply_count patch for $MANUAL_GERRIT_TOPIC done ========\n"

	return $((patch_apply_count))
}

