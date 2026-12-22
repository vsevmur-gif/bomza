#include "MiOSLab.h"
#include "LabSelectionFilter.h"
#include <assert.h>
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <sys/file.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

static void checkItems(int root,const char *id,LabSelection session,char tag,bool fresh) {
    for(int area=LabFiles;area<=LabSettings;area++) {
        unsigned char buf[5]={0}, value[5]={tag,0,(unsigned char)area,session.bytes[0],255};
        if(fresh) {
            assert(LabRead(root,id,&session,area,"sample",buf,sizeof(buf))<0);
            assert(LabWrite(root,id,&session,area,"sample",value,sizeof(value)));
        }
        assert(LabRead(root,id,&session,area,"sample",buf,sizeof(buf))==5);
        assert(!memcmp(buf,value,sizeof(buf)));
        assert(LabRead(root,id,&session,area,"sample",buf,4)<0);
    }
}
static void widget(int root,char profile,bool fresh) {
    pid_t pid=fork();
    assert(pid>=0);
    if (!pid) {
        LabSelection snapshot;
        assert(!LabSelect(root,LAB_WIDGET,profile,true,&snapshot));
        bool ok=LabAttach(root,LAB_WIDGET,profile,&snapshot);
        assert(ok==LAB_WIDGET_ENABLED);
        if(ok) checkItems(root,LAB_WIDGET,snapshot,'w',fresh);
        _exit(0);
    }
    int status;
    assert(waitpid(pid,&status,0)==pid && WIFEXITED(status) && WEXITSTATUS(status)==0);
}
int main(int argc,char **argv) {
    assert(argc==2);
    int root=open(argv[1],O_RDONLY|O_DIRECTORY|O_NOFOLLOW);
    assert(root>=0);
    LabSelection a,b,again;
    assert(!LabAttach(root,LAB_HOST,'A',&a));
    assert(!LabSelect(root,LAB_HOST,'A',false,&a));
    assert(!LabSelect(root,"com.apple.UIKit",'A',true,&a));
    assert(!LabSelect(root,LAB_HOST,'Z',true,&a));
    assert(!LabWrite(root,LAB_HOST,&a,LabFiles,"sample","x",1));
    assert(LabSelect(root,LAB_HOST,'A',true,&a));
    assert(!LabAttach(root,LAB_HOST,'B',&b));
    assert(!LabWrite(root,LAB_HOST,&a,LabFiles,"../x","x",1));
    checkItems(root,LAB_HOST,a,'h',true); widget(root,'A',true);
    assert(LabSelect(root,LAB_HOST,'B',true,&b));
    assert(!LabWrite(root,LAB_HOST,&a,LabSettings,"sample","x",1));
    char previous[5]="old";
    assert(LabRead(root,LAB_HOST,&a,LabFiles,"sample",previous,5)<0);
    assert(!memcmp(previous,(char[5]){0},5));
    checkItems(root,LAB_HOST,b,'h',true); widget(root,'B',true);
    assert(LabSelect(root,LAB_HOST,'A',true,&again));
    assert(!LabWrite(root,LAB_HOST,&a,LabFiles,"sample","x",1));
    assert(!LabWrite(root,LAB_HOST,&b,LabSettings,"sample","x",1));
    checkItems(root,LAB_HOST,again,'h',false); widget(root,'A',false);
    assert(!LabAttach(root,"com.apple.springboard",'A',&a));
    int lock=openat(root,".lock",O_RDONLY);
    assert(lock>=0 && flock(lock,LOCK_EX|LOCK_NB)==0);
    assert(!LabAttach(root,LAB_HOST,'A',&a));
    close(lock);
    assert(LabAttach(root,LAB_HOST,'A',&a));
    assert(symlinkat("/tmp",root,"A/app/files/bad")==0);
    char out[8];
    assert(LabRead(root,LAB_HOST,&a,LabFiles,"bad",out,sizeof(out))<0);
    assert(renameat(root,"A/app/files",root,"A/app/saved")==0);
    assert(symlinkat("saved",root,"A/app/files")==0);
    assert(!LabWrite(root,LAB_HOST,&a,LabFiles,"sample","z",1));
    int fd=openat(root,".selected",O_WRONLY|O_TRUNC);
    assert(fd>=0 && write(fd,"A",1)==1); close(fd);
    assert(!LabAttach(root,LAB_HOST,'A',&b));
    assert(!LabWrite(root,LAB_HOST,&a,LabSettings,"sample","x",1));
    assert(unlinkat(root,".selected",0)==0);
    assert(!LabAttach(root,LAB_HOST,'A',&b));
    close(root);
    return 0;
}
