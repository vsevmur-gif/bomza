#include "MiOSLab.h"
#include "LabSelectionFilter.h"
#include <assert.h>
#include <fcntl.h>
#include <signal.h>
#include <sys/wait.h>
#include <unistd.h>

int main(int argc,char **argv) {
    assert(argc==2);
    int root=open(argv[1],O_RDONLY|O_DIRECTORY|O_NOFOLLOW);
    assert(root>=0);
    int ready[2];
    assert(pipe(ready)==0);
    pid_t pid=fork();
    assert(pid>=0);
    if (!pid) {
        close(ready[0]);
        int lease=LabBeginHost(root,LAB_HOST);
        assert(lease>=0);
        LabSelection choice;
        assert(LabSelect(root,LAB_HOST,'A',true,&choice));
        assert(write(ready[1],"!",1)==1);
        close(ready[1]);
        for (;;) pause();
    }
    close(ready[1]);
    char b=0;
    assert(read(ready[0],&b,1)==1);
    close(ready[0]);
    LabSelection live,blocked;
    bool attached=LabAttach(root,LAB_WIDGET,'A',&live);
    bool wrote=attached && LabWrite(root,LAB_WIDGET,&live,LabFiles,"note","A",1);
    bool refused=LabBeginHost(root,LAB_WIDGET)<0 && LabBeginHost(root,LAB_HOST)<0;
    assert(kill(pid,SIGKILL)==0);
    int status;
    assert(waitpid(pid,&status,0)==pid && WIFSIGNALED(status));
    assert(wrote && refused);
    assert(faccessat(root,".selected",F_OK,0)==0);
    assert(!LabAttach(root,LAB_WIDGET,'A',&blocked));
    assert(!LabWrite(root,LAB_WIDGET,&live,LabFiles,"note","B",1));
    assert(LabRead(root,LAB_WIDGET,&live,LabFiles,"note",&b,1)<0 && !b);
    int lease=LabBeginHost(root,LAB_HOST);
    assert(lease>=0 && !LabAttach(root,LAB_WIDGET,'A',&blocked));
    assert(LabSelect(root,LAB_HOST,'A',true,&blocked));
    assert(!LabWrite(root,LAB_WIDGET,&live,LabFiles,"note","B",1));
    assert(LabAttach(root,LAB_WIDGET,'A',&live));
    assert(LabRead(root,LAB_WIDGET,&live,LabFiles,"note",&b,1)==1 && b=='A');
    close(lease);
    close(root);
    return 0;
}
