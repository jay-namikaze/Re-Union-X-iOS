# Private resource preparation

The standalone scripts build bnnm's public extractor at `d7aa4c3aca63cb221574ff1640c8e526e3eecaff` in a private Linux workspace and export map, stage and map LWF paths from an authorized `misc.mp4` set. The wrappers distribute neither its binary nor its third-party implementation while its redistribution terms remain unresolved. [Pinned source](https://github.com/bnnm/vgm-tools/tree/d7aa4c3aca63cb221574ff1640c8e526e3eecaff/misc/khuxdecrypt3_r3/src)

Place the matching `misc.png` and any numbered continuations beside `misc.mp4`. The output path must be new.

```sh
bash tools/resource-preparation/build-extractor.sh /private/tools
bash tools/resource-preparation/extract-room-files.sh /private/tools/khuxdecrypt3 /private/input/misc.mp4 /private/room-files
```

**Prepare authorized resources** is a manual Actions workflow for the default branch of a private repository. Provision a trusted Linux self-hosted runner labelled `authorized-resource-prep`, configure the protected environment with that name, set its `AUTHORIZED_RESOURCE_ROOT` variable, and stage the input folder on the runner. Supply simple input and output folder names when dispatching. The runner needs Bash, Git, a C compiler and Python 3. Output stays under the same private staging root. No Actions artifacts are uploaded. The public repository and GitHub-hosted runners are outside this workflow's staging path.
