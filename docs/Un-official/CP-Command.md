docker cp "C:\Users\Soroush\Downloads\RaviOS-application-manager\download_tmp\starship-1.27.0.tar.gz" "ravios-dev:/workspace/dl/starship/starship-1.27.0.tar.gz"



PS D:\RaviOS> docker exec ravios-dev sh -c "sha256sum /workspace/dl/llvm-project/llvm-project-22.1.8.src.tar.xz; grep 'llvm-project-22.1.8.src.tar.xz' /workspace/buildroot/package/llvm-project/llvm-project.hash"
922f1817a0df7b1489272d18134ee0087a8b068828f87ac63b9861b1a9965888  /workspace/dl/llvm-project/llvm-project-22.1.8.src.tar.xz
sha256  922f1817a0df7b1489272d18134ee0087a8b068828f87ac63b9861b1a9965888  llvm-project-22.1.8.src.tar.xz





check on host:
docker exec ravios-dev sh -c "ps -ef | grep -E 'make|wget|cmake|llvm' | grep -v grep"


zip:
docker run --rm -v ravios_buildroot-dl:/data -v ~/Desktop/download_tmp:/backup busybox sh -c "cp -a /data/. /backup/"

unzip:
docker run --rm -v ravios_buildroot-dl:/data -v ~/Desktop:/backup alpine sh -c "apk add --no-cache unzip && unzip -o /backup/download_tmp.zip -d /data/"