// Each invocation is a new process. No inherited descriptors or session objects.
#include "MiOSLab.h"
#include "LabSelectionFilter.h"
#include <assert.h>
#include <fcntl.h>
#include <string.h>
#include <unistd.h>
int main(int argc, char **argv) {
    assert(argc==6);
    int root=open(argv[1],O_RDONLY|O_DIRECTORY|O_NOFOLLOW);
    assert(root>=0);
    const char *bundle=argv[2];
    char profile=argv[3][0];
    const char *action=argv[4], *text=argv[5];
    LabSelection live={{0}};
    char buf[128]={0};
    assert(LabRead(root,bundle,&live,LabFiles,"note",buf,sizeof(buf))<0);
    if (!strcmp(action,"blocked")) {
        assert(!LabAttach(root,bundle,profile,&live));
        assert(!LabWrite(root,bundle,&live,LabSettings,"color",text,1));
    } else if (!strcmp(action,"launch")) {
        assert(LabClearSelection(root,bundle,&live));
        assert(!LabAttach(root,bundle,'A',&live));
        assert(!LabAttach(root,bundle,'B',&live));
        assert(!LabWrite(root,bundle,&live,LabFiles,"note",text,strlen(text)));
    } else {
        if (!strcmp(bundle,LAB_HOST)) {
            assert(LabSelect(root,bundle,profile,true,&live));
        } else {
            assert(!LabClearSelection(root,bundle,&live));
            assert(!LabSelect(root,bundle,profile,true,&live));
            assert(LabAttach(root,bundle,profile,&live));
        }
        unsigned char color=(unsigned char)(profile=='B');
        if (!strcmp(action,"save")) {
            assert(LabWrite(root,bundle,&live,LabFiles,"note",text,strlen(text)));
            assert(LabWrite(root,bundle,&live,LabSettings,"color",&color,1));
        } else assert(!strcmp(action,"verify"));
        assert(LabRead(root,bundle,&live,LabFiles,"note",buf,sizeof(buf))==(ssize_t)strlen(text));
        assert(!memcmp(text,buf,strlen(text)));
        assert(LabRead(root,bundle,&live,LabSettings,"color",buf,sizeof(buf))==1);
        assert((unsigned char)buf[0]==color);
    }
    close(root);
    return 0;
}
