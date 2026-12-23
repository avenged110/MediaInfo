/*  Copyright (c) MediaArea.net SARL. All Rights Reserved.
 *
 *  Use of this source code is governed by a zlib-style license that can
 *  be found in the License.txt file in the root of the source tree.
 */

//---------------------------------------------------------------------------
#include "ZenLib/PreComp.h"
//---------------------------------------------------------------------------

//---------------------------------------------------------------------------
#include "ZenLib/Conf_Internal.h"
//---------------------------------------------------------------------------

#include "ZenLib/FileName.h"
//---------------------------------------------------------------------------
    #ifdef ZENLIB_STANDARD
            #include <cstdio>
        #include <sys/stat.h>
            #include <unistd.h>
            #include <fcntl.h>
            #include <cerrno>
            #include <cstdlib>
            #include <cstring>
            #include <dirent.h>
            #include <algorithm>
            #ifndef O_DIRECTORY
                #define O_DIRECTORY 0
            #endif
            #ifndef O_CLOEXEC
                #define O_CLOEXEC 0
            #endif
        #include <fstream>
        using namespace std;
        #ifndef S_ISDIR
            #define S_ISDIR(mode) (((mode)&S_IFMT) == S_IFDIR)
        #endif
        #ifndef S_ISREG
            #define S_ISREG(mode) (((mode)&S_IFMT) == S_IFREG)
        #endif
    #endif
#include "ZenLib/OS_Utils.h"
#include "ZenLib/File.h"

//---------------------------------------------------------------------------

//---------------------------------------------------------------------------
namespace ZenLib
{

//---------------------------------------------------------------------------
//Names for the wide functions of Windows, also without Unicode (UTF-8 text), with the extended-length prefix if needed (see FileName_To_Wide())

//---------------------------------------------------------------------------
//Index of the opened stream storage for the directory test of Size_Get() (0: not tested, 1: not a directory, 2: directory)
#if !defined(ZENLIB_USEWX) && defined(ZENLIB_STANDARD)
    static int File_IsDirectory_Index()
    {
        static const int Index=std::ios_base::xalloc();
        return Index;
    }
#endif

//---------------------------------------------------------------------------
// Debug
#ifdef ZENLIB_DEBUG
    #include <stdio.h>
    #include <windows.h>
    namespace ZenLib_File_Debug
    {
        FILE* F;
        std::string Debug;
        SYSTEMTIME st_In;

        void Debug_Open(bool Out)
        {
            F=fopen("C:\\Temp\\ZenLib_Debug.txt", "a+t");
            Debug.clear();
            SYSTEMTIME st;
            GetLocalTime( &st );

            char Duration[100];
            if (Out)
            {
                FILETIME ft_In;
                if (SystemTimeToFileTime(&st_In, &ft_In))
                {
                    FILETIME ft_Out;
                    if (SystemTimeToFileTime(&st, &ft_Out))
                    {
                        ULARGE_INTEGER UI_In;
                        UI_In.HighPart=ft_In.dwHighDateTime;
                        UI_In.LowPart=ft_In.dwLowDateTime;

                        ULARGE_INTEGER UI_Out;
                        UI_Out.HighPart=ft_Out.dwHighDateTime;
                        UI_Out.LowPart=ft_Out.dwLowDateTime;

                        ULARGE_INTEGER UI_Diff;
                        UI_Diff.QuadPart=UI_Out.QuadPart-UI_In.QuadPart;

                        FILETIME ft_Diff;
                        ft_Diff.dwHighDateTime=UI_Diff.HighPart;
                        ft_Diff.dwLowDateTime=UI_Diff.LowPart;

                        SYSTEMTIME st_Diff;
                        if (FileTimeToSystemTime(&ft_Diff, &st_Diff))
                        {
                            sprintf(Duration, "%02hd:%02hd:%02hd.%03hd", st_Diff.wHour, st_Diff.wMinute, st_Diff.wSecond, st_Diff.wMilliseconds);
                        }
                        else
                            strcpy(Duration, "            ");
                    }
                    else
                        strcpy(Duration, "            ");

                }
                else
                    strcpy(Duration, "            ");
            }
            else
            {
                st_In=st;
                strcpy(Duration, "            ");
            }

            fprintf(F,"                                       %02hd:%02hd:%02hd.%03hd %s", st.wHour, st.wMinute, st.wSecond, st.wMilliseconds, Duration);
        }

        void Debug_Close()
        {
            Debug += "\r\n";
            fwrite(Debug.c_str(), Debug.size(), 1, F); \
            fclose(F);
        }
    }
    using namespace ZenLib_File_Debug;

    #define ZENLIB_DEBUG1(_NAME,_TOAPPEND) \
        Debug_Open(false); \
        Debug+=", ";Debug+=_NAME; \
        _TOAPPEND; \
        Debug_Close();

    #define ZENLIB_DEBUG2(_NAME,_TOAPPEND) \
        Debug_Open(true); \
        Debug+=", ";Debug+=_NAME; \
        _TOAPPEND; \
        Debug_Close();
#else // ZENLIB_DEBUG
    #define ZENLIB_DEBUG1(_NAME,_TOAPPEND)
    #define ZENLIB_DEBUG2(_NAME,_TOAPPEND)
#endif // ZENLIB_DEBUG

//***************************************************************************
// Constructor/Destructor
//***************************************************************************

//---------------------------------------------------------------------------
File::File()
{
        #ifdef ZENLIB_STANDARD
            File_Handle=NULL;
        #endif
    Position=(int64u)-1;
    Size=(int64u)-1;
}

File::File(Ztring File_Name, access_t Access)
{
        #ifdef ZENLIB_STANDARD
            File_Handle=NULL;
        #endif
    Position=(int64u)-1;
    Size=(int64u)-1;
    Open(File_Name, Access);
}

//---------------------------------------------------------------------------
File::~File()
{
    Close();
}

//***************************************************************************
// Open/Close
//***************************************************************************

//---------------------------------------------------------------------------
bool File::Open (const tstring &File_Name_, access_t Access)
{
    Close();

    ZENLIB_DEBUG1(      "File Open",
                        Debug+=", File_Name="; Debug +=Ztring(File_Name_).To_UTF8();)

    File_Name=File_Name_;

    if (File_Name.empty())
        return false;

        #ifdef ZENLIB_STANDARD
            /*
            int access;
            switch (Access)
            {
                case Access_Read         : access=O_BINARY|O_RDONLY          ; break;
                case Access_Write        : access=O_BINARY|O_WRONLY|O_CREAT|O_TRUNC  ; break;
                case Access_Read_Write   : access=O_BINARY|O_RDWR  |O_CREAT  ; break;
                case Access_Write_Append : access=O_BINARY|O_WRONLY|O_CREAT|O_APPEND ; break;
                default                  : access=0                          ;
            }
            File_Handle=open(FileName_To_Native(File_Name).c_str(), access);
            return File_Handle!=-1;
            */
            ios_base::openmode mode;
            switch (Access)
            {
                case Access_Write        : mode=ios_base::binary|ios_base::in|ios_base::out; break;
                case Access_Read_Write   : mode=ios_base::binary|ios_base::in|ios_base::out; break;
                case Access_Write_Append : if (!Exists(File_Name))
                                                mode=ios_base::binary|ios_base::out;
                                           else
                                                mode=ios_base::binary|ios_base::out|ios_base::app;
                                           break;
                default                  : mode = ios_base::binary | ios_base::in;
            }
            File_Handle=new fstream(FileName_To_Native(File_Name).c_str(), mode);
            if (!((fstream*)File_Handle)->is_open())
            {
                delete (fstream*)File_Handle; File_Handle=NULL;
                return false;
            }
            return true;
        #endif
}

//---------------------------------------------------------------------------
bool File::Create (const Ztring &File_Name_, bool OverWrite)
{
    Close();

    ZENLIB_DEBUG1(      "File Create",
                        Debug+=", File_Name="; Debug +=Ztring(File_Name_).To_UTF8();)

    File_Name=File_Name_;

        #ifdef ZENLIB_STANDARD
            /*
            int access;
            switch (OverWrite)
            {
                case false        : access=O_BINARY|O_CREAT|O_WRONLY|O_EXCL ; break;
                default           : access=O_BINARY|O_CREAT|O_WRONLY|O_TRUNC; break;
            }
            File_Handle=open(FileName_To_Native(File_Name).c_str(), access);
            return  File_Handle!=-1;
            */
            /*ios_base::openmode mode;

            switch (OverWrite)
            {
                //case false         : mode=          ; break;
                default                  : mode=0                            ; break;
            }*/
            ios_base::openmode access;

            if (!OverWrite && Exists(File_Name))
                return false;

            access=ios_base::binary|ios_base::in|ios_base::out|ios_base::trunc;

            File_Handle=new fstream(FileName_To_Native(File_Name).c_str(), access);
            return ((fstream*)File_Handle)->is_open();
        #endif
}

//---------------------------------------------------------------------------
void File::Close ()
{
    #ifdef ZENLIB_DEBUG
        bool isOpen=false;
            #ifdef ZENLIB_STANDARD
                if (File_Handle!=NULL)
            #endif
            {
                ZENLIB_DEBUG1(      "File Close",
                                    Debug+=", File_Name="; Debug+=Ztring(File_Name).To_UTF8();)
                isOpen=true;
            }
    #endif

        #ifdef ZENLIB_STANDARD
            //close(File_Handle); File_Handle=-1;
            delete (fstream*)File_Handle; File_Handle=NULL;
        #endif
    Position=(int64u)-1;
    Size=(int64u)-1;

    #ifdef ZENLIB_DEBUG
        if (isOpen)
        {
            ZENLIB_DEBUG2(      "File Close",
                                )
        }
    #endif
}

//***************************************************************************
// Read/Write
//***************************************************************************

//---------------------------------------------------------------------------
size_t File::Read (int8u* Buffer, size_t Buffer_Size_Max)
{
    ZENLIB_DEBUG1("File Read",
        Debug += ", File_Name="; Debug += Ztring(File_Name).To_UTF8(); Debug += ", MaxSize="; Debug += Ztring::ToZtring(Buffer_Size_Max).To_UTF8())

    #ifdef ZENLIB_STANDARD
        if (File_Handle == NULL)
        #endif
        return 0;

        #ifdef ZENLIB_STANDARD
            //return read((int)File_Handle, Buffer, Buffer_Size_Max);
            if (Position==(int64u)-1)
                Position_Get();
            if (Size==(int64u)-1)
                Size_Get();
            if (Position!=(int64u)-1 && Position+Buffer_Size_Max>Size)
                Buffer_Size_Max=(size_t)(Size-Position); //We don't want to enable eofbit (impossible to seek after)
            ((fstream*)File_Handle)->read((char*)Buffer, Buffer_Size_Max);
            size_t ByteRead=((fstream*)File_Handle)->gcount();
            Position+=ByteRead;
            return ByteRead;
        #endif
}

//---------------------------------------------------------------------------
size_t File::Write (const int8u* Buffer, size_t Buffer_Size)
{
        #ifdef ZENLIB_STANDARD
            if (File_Handle==NULL)
        #endif
        return 0;

        #ifdef ZENLIB_STANDARD
            //return write(File_Handle, Buffer, Buffer_Size);
            ((fstream*)File_Handle)->write((char*)Buffer, Buffer_Size);
            if (((fstream*)File_Handle)->bad())
            {
                Position=(int64u)-1;
                return 0;
            }
            else
            {
                if (Position!=(int64u)-1)
                    Position+=Buffer_Size;
                return Buffer_Size;
            }
        #endif
}

//---------------------------------------------------------------------------
bool File::Truncate (int64u Offset)
{
    if (File_Handle==NULL)
        return false;

        #ifdef ZENLIB_STANDARD
                //Need to close the file, use truncate, reopen it
                if (Offset==(int64u)-1)
                    Offset=Position_Get();
                Ztring File_Name_Sav=File_Name;
                Close();
                if (truncate(FileName_To_Native(File_Name_Sav).c_str(), Offset))
                    return false;
                if (!Open(File_Name_Sav, Access_Read_Write))
                    return false;
                GoTo(0, FromEnd);
                return true;
        #endif
}

//---------------------------------------------------------------------------
size_t File::Write (const Ztring &ToWrite)
{
    std::string AnsiString=ToWrite.To_UTF8();
    return Write((const int8u*)AnsiString.c_str(), AnsiString.size());
}

//***************************************************************************
// Moving
//***************************************************************************

//---------------------------------------------------------------------------
bool File::GoTo (int64s Position_ToMove, move_t MoveMethod)
{
    ZENLIB_DEBUG1(      "File GoTo",
                        Debug+=", File_Name="; Debug+=Ztring(File_Name).To_UTF8(); Debug+="File GoTo: "; Debug +=Ztring(File_Name).To_UTF8(); Debug+=", MoveMethod="; Debug +=Ztring::ToZtring(MoveMethod).To_UTF8(); Debug+=", MaxSize="; Debug +=Ztring::ToZtring(Position_ToMove).To_UTF8())

        #ifdef ZENLIB_STANDARD
            if (File_Handle==NULL)
        #endif
        return false;

    Position=(int64u)-1; //Disabling memory
        #ifdef ZENLIB_STANDARD
            /*
            int fromwhere;
            switch (MoveMethod)
            {
                case FromBegin : fromwhere=SEEK_SET; break;
                case FromCurrent : fromwhere=SEEK_CUR; break;
                case FromEnd : fromwhere=SEEK_END; break;
                default : fromwhere=SEEK_CUR; break;
            }
            return lseek(File_Handle, Position, fromwhere)!=-1;
            */
            ios_base::seekdir dir;
            switch (MoveMethod)
            {
                case FromBegin   : dir=ios_base::beg; break;
                case FromCurrent : dir=ios_base::cur; break;
                case FromEnd     : dir=ios_base::end; break;
                default          : dir=ios_base::beg;
            }
            ((fstream*)File_Handle)->seekg((streamoff)Position_ToMove, dir);
            return !((fstream*)File_Handle)->fail();
        #endif
}

//---------------------------------------------------------------------------
int64u File::Position_Get ()
{
        if (Position!=(int64u)-1)
            return Position;

    ZENLIB_DEBUG1(      "File Position_Get",
                        Debug+=", File_Name="; Debug+=Ztring(File_Name).To_UTF8())

        #ifdef ZENLIB_STANDARD
            if (File_Handle==NULL)
        #endif
        return (int64u)-1;

        #ifdef ZENLIB_STANDARD
            Position=((fstream*)File_Handle)->tellg();
            return Position;
        #endif
}

//***************************************************************************
// Attributes
//***************************************************************************

//---------------------------------------------------------------------------
int64u File::Size_Get()
{
        #ifdef ZENLIB_STANDARD
            if (File_Handle==NULL)
        #endif
        return 0;

        #ifdef ZENLIB_STANDARD
            /*
            int CurrentPos=lseek(File_Handle, 0, SEEK_CUR);
            int64u File_Size;
            File_Size=lseek(File_Handle, 0, SEEK_END);
            lseek(File_Handle, CurrentPos, SEEK_SET);
            */
            //A directory has no size, as with Sizes_Get() and on Windows where it can not be opened: the end of a directory is not a size (e.g. 0x7FFFFFFFFFFFFFFF on ext4)
            long& IsDirectory=((fstream*)File_Handle)->iword(File_IsDirectory_Index()); //Tested once per opened file, a stat() may be a round trip to a server
            if (!IsDirectory)
            {
                struct stat Stat;
                IsDirectory=(!stat(FileName_To_Native(File_Name).c_str(), &Stat) && S_ISDIR(Stat.st_mode))?2:1;
            }
            if (IsDirectory==2)
            {
                Size=0;
                return Size;
            }
            fstream::pos_type CurrentPos=((fstream*)File_Handle)->tellg();
            if (CurrentPos!=(fstream::pos_type)-1)
            {
                ((fstream*)File_Handle)->seekg(0, ios_base::end);
                Size=((fstream*)File_Handle)->tellg();
                ((fstream*)File_Handle)->seekg(CurrentPos);
            }
            else
                Size=(int64u)-1;
        #endif
            return Size;
}

//---------------------------------------------------------------------------
Ztring File::Created_Get()
{
        #ifdef ZENLIB_STANDARD
            if (File_Handle==NULL)
        #endif
        return Ztring();

        #ifdef ZENLIB_STANDARD
            #if   defined MACOS || defined MACOSX
                struct stat Stat;
                int Result=stat(FileName_To_Native(File_Name).c_str(), &Stat);
                if (Result<0)
                    return __T(""); //Error
                Ztring Time; Time.Date_From_Seconds_1970((int64s)Stat.st_birthtime);
                return Time;
            #else
                return __T(""); //Not implemented
            #endif //defined(LINUX) && defined(LINUX_STATX)
        #endif
}

//---------------------------------------------------------------------------
//---------------------------------------------------------------------------
Ztring File::Created_Local_Get()
{
        #ifdef ZENLIB_STANDARD
            if (File_Handle==NULL)
        #endif
        return Ztring();

        #ifdef ZENLIB_STANDARD
            #if   defined MACOS || defined MACOSX
                struct stat Stat;
                int Result=stat(FileName_To_Native(File_Name).c_str(), &Stat);
                if (Result<0)
                    return __T(""); //Error
                Ztring Time; Time.Date_From_Seconds_1970_Local((int64s)Stat.st_birthtime);
                return Time;
            #else
                return __T(""); //Not implemented
            #endif //defined(LINUX) && defined(LINUX_STATX)
        #endif
}

//---------------------------------------------------------------------------
Ztring File::Modified_Get()
{
        #ifdef ZENLIB_STANDARD
            if (File_Handle==NULL)
        #endif
        return Ztring();

        #ifdef ZENLIB_STANDARD
            struct stat Stat;
            int Result=stat(FileName_To_Native(File_Name).c_str(), &Stat);
            if (Result<0)
                return __T(""); //Error
            Ztring Time; Time.Date_From_Seconds_1970((int64s)Stat.st_mtime);
            return Time;
        #endif
}

//---------------------------------------------------------------------------
Ztring File::Modified_Local_Get()
{
        #ifdef ZENLIB_STANDARD
            if (File_Handle==NULL)
        #endif
        return Ztring();

        #ifdef ZENLIB_STANDARD
            struct stat Stat;
            int Result=stat(FileName_To_Native(File_Name).c_str(), &Stat);
            if (Result<0)
                return __T(""); //Error
            Ztring Time; Time.Date_From_Seconds_1970_Local(Stat.st_mtime);
            return Time;
        #endif
}

//---------------------------------------------------------------------------
bool File::Opened_Get()
{
        #ifdef ZENLIB_STANDARD
            //return File_Handle!=-1;
            return File_Handle!=NULL && ((fstream*)File_Handle)->is_open();
        #endif
}

//***************************************************************************
// Helpers
//***************************************************************************

//---------------------------------------------------------------------------
int64u File::Size_Get(const Ztring &File_Name)
{
    File F(File_Name);
    return F.Size_Get();
}

//---------------------------------------------------------------------------

#if !defined(ZENLIB_USEWX) && defined(ZENLIB_STANDARD) && !defined(WINDOWS)
//---------------------------------------------------------------------------
//ASCII lower case of a name
static std::string Sizes_Get_Lower(const std::string& Name)
{
    std::string Lower(Name);
    for (size_t Pos=0; Pos<Lower.size(); Pos++)
        if (Lower[Pos]>='A' && Lower[Pos]<='Z')
            Lower[Pos]+='a'-'A';
    return Lower;
}

//---------------------------------------------------------------------------
//The file of a name in the directory surely does not exist as it is not in the sorted listing of the directory (only ASCII names, as a file
//system may find a name under another form with Unicode normalization or case folding). Not for a name the file system may find under another
//form: non-ASCII, characters mapped by some file systems (e.g. CIFS, WSL drives), a short name with a tilde (FAT, NTFS), a trailing dot or space
//(removed by Windows file systems), a sub-directory; the case of the names is ignored if the directory ignores it
static bool Sizes_Get_IsNotListed(int Directory, const std::vector<std::string>& Listed, std::vector<std::string>& Listed_Lower, int& Listed_Case, const char* Name)
{
    size_t Name_Size=strlen(Name);
    if (!Name_Size || Name[Name_Size-1]=='.' || Name[Name_Size-1]==' ')
        return false;
    for (size_t Pos=0; Pos<Name_Size; Pos++)
    {
        unsigned char Value=(unsigned char)Name[Pos];
        if (Value<0x20 || Value>=0x7F || strchr("/\\:*?\"<>|~", Value))
            return false;
    }
    if (std::binary_search(Listed.begin(), Listed.end(), std::string(Name, Name_Size)))
        return false;

    //Case of the names in the directory, from a listed name with its letters in the other case
    if (Listed_Case==-1)
    {
        Listed_Case=2;
        for (size_t Pos=0; Pos<Listed.size(); Pos++)
        {
            std::string Other(Listed[Pos]);
            bool HasLetter=false;
            for (size_t Pos2=0; Pos2<Other.size(); Pos2++)
            {
                if (Other[Pos2]>='a' && Other[Pos2]<='z')
                {
                    Other[Pos2]-='a'-'A';
                    HasLetter=true;
                }
                else if (Other[Pos2]>='A' && Other[Pos2]<='Z')
                {
                    Other[Pos2]+='a'-'A';
                    HasLetter=true;
                }
            }
            if (!HasLetter || std::binary_search(Listed.begin(), Listed.end(), Other))
                continue;
            struct stat Stat;
            if (!fstatat(Directory, Other.c_str(), &Stat, AT_SYMLINK_NOFOLLOW))
                Listed_Case=1;
            else if (errno==ENOENT)
            {
                if (fstatat(Directory, Listed[Pos].c_str(), &Stat, AT_SYMLINK_NOFOLLOW))
                    continue; //Listed name not found anymore (e.g. deleted after the listing), not a test of the case
                Listed_Case=0;
            }
            break;
        }
        if (Listed_Case==1)
        {
            Listed_Lower.reserve(Listed.size());
            for (size_t Pos=0; Pos<Listed.size(); Pos++)
                Listed_Lower.push_back(Sizes_Get_Lower(Listed[Pos]));
            std::sort(Listed_Lower.begin(), Listed_Lower.end());
        }
    }
    switch (Listed_Case)
    {
        case 0 : return true;
        case 1 : return !std::binary_search(Listed_Lower.begin(), Listed_Lower.end(), Sizes_Get_Lower(std::string(Name, Name_Size)));
        default: return false;
    }
}
#endif

//---------------------------------------------------------------------------
std::vector<int64u> File::Sizes_Get(const std::vector<Ztring> &File_Names, std::vector<bool>* NotFound)
{
    std::vector<int64u> Sizes;
    if (NotFound)
        NotFound->assign(File_Names.size(), false);
    if (File_Names.empty())
        return Sizes;
    Sizes.reserve(File_Names.size());

    #if   !defined(ZENLIB_USEWX) && defined(ZENLIB_STANDARD) && !defined(WINDOWS)
        //Status of each file from its name relative to the directory opened once, quicker than from the full path (parsed again for each file)
        std::string First=FileName_To_Native(File_Names[0]);
        size_t Name_Pos=First.rfind('/');
        Name_Pos=(Name_Pos==std::string::npos)?0:(Name_Pos+1);
        int Directory=open(Name_Pos?First.substr(0, Name_Pos).c_str():".", O_RDONLY|O_DIRECTORY|O_CLOEXEC);

        //With many files (e.g. a sequence with missing files), names from one listing of the directory: no status for a name not listed, a call
        //per name being slow on some file systems (network, WSL drives); the listing is dropped if the directory has many more names or a
        //non-ASCII name
        std::vector<std::string> Listed;
        std::vector<std::string> Listed_Lower; //ASCII lower case, for a directory where the case is ignored
        bool Listed_IsValid=false;
        int  Listed_Case=-1; //0: case taken into account, 1: case ignored, 2: unknown
        if (Directory!=-1 && File_Names.size()>=32)
        {
            int Directory_Listed=openat(Directory, ".", O_RDONLY|O_DIRECTORY|O_CLOEXEC); //fdopendir() takes the descriptor
            DIR* Dir=Directory_Listed!=-1?fdopendir(Directory_Listed):NULL;
            if (Dir)
            {
                size_t Listed_Max=File_Names.size()*4+64;
                Listed_IsValid=true;
                for (;;)
                {
                    errno=0;
                    struct dirent* Entry=readdir(Dir);
                    if (!Entry)
                    {
                        if (errno)
                            Listed_IsValid=false;
                        break;
                    }
                    if (Listed.size()>=Listed_Max)
                    {
                        Listed_IsValid=false;
                        break;
                    }
                    const char* Name=Entry->d_name;
                    while (*Name && (unsigned char)*Name<0x80)
                        Name++;
                    if (*Name)
                    {
                        Listed_IsValid=false; //A non-ASCII name may be found under an ASCII name (Unicode normalization or case folding)
                        break;
                    }
                    Listed.push_back(Entry->d_name);
                }
                closedir(Dir);
                if (Listed_IsValid)
                    std::sort(Listed.begin(), Listed.end());
                else
                    Listed.clear();
            }
            else if (Directory_Listed!=-1)
                close(Directory_Listed);
        }

        for (size_t Pos=0; Pos<File_Names.size(); Pos++)
        {
            std::string Name=Pos?FileName_To_Native(File_Names[Pos]):First;
            struct stat Stat;
            int Result;
            if (Directory!=-1 && Name.size()>Name_Pos && Name[Name_Pos]!='/' && !Name.compare(0, Name_Pos, First, 0, Name_Pos))
            {
                if (Listed_IsValid && Sizes_Get_IsNotListed(Directory, Listed, Listed_Lower, Listed_Case, Name.c_str()+Name_Pos))
                {
                    Sizes.push_back(0);
                    if (NotFound)
                        (*NotFound)[Pos]=true;
                    continue;
                }
                Result=fstatat(Directory, Name.c_str()+Name_Pos, &Stat, 0);
            }
            else
                Result=stat(Name.c_str(), &Stat);
            if (Result && errno==EOVERFLOW)
                Sizes.push_back(Size_Get(File_Names[Pos])); //Status not representable (e.g. 32-bit time or size), size from the file
            else
            {
                if (NotFound && Result && (errno==ENOENT || errno==ENOTDIR))
                    (*NotFound)[Pos]=true;
                Sizes.push_back((!Result && S_ISREG(Stat.st_mode))?((int64u)Stat.st_size):0);
            }
        }
        if (Directory!=-1)
            close(Directory);
        return Sizes;
    #endif

    //Size from each file
    for (size_t Pos=0; Pos<File_Names.size(); Pos++)
        Sizes.push_back(Size_Get(File_Names[Pos]));
    return Sizes;
}

//---------------------------------------------------------------------------
Ztring File::Created_Get(const Ztring &File_Name)
{
    File F(File_Name);
    return F.Created_Get();
}

//---------------------------------------------------------------------------
Ztring File::Modified_Get(const Ztring &File_Name)
{
    File F(File_Name);
    return F.Modified_Get();
}

//---------------------------------------------------------------------------
bool File::Exists(const Ztring &File_Name)
{
    ZENLIB_DEBUG1(      "File Exists",
                        Debug+=", File_Name="; Debug+=Ztring(File_Name).To_UTF8())

    if (File_Name.empty())
        return false;

        #ifdef ZENLIB_STANDARD
            struct stat buffer;
            int         status;
            status=stat(FileName_To_Native(File_Name).c_str(), &buffer);
            return status==0 && S_ISREG(buffer.st_mode);
        #endif
}

//---------------------------------------------------------------------------
Ztring File::RealName_Get(const Ztring &File_Name)
{
    if (File_Name.empty())
        return Ztring();

            char* Real=realpath(FileName_To_Native(File_Name).c_str(), NULL);
            if (Real)
            {
                Ztring ToReturn=FileName_From_Native(Real);
                free(Real);
                return ToReturn;
            }
    return FileName::Absolute_Get(File_Name);
}

//---------------------------------------------------------------------------
bool File::Copy(const Ztring &Source, const Ztring &Destination, bool OverWrite)
{
        #ifdef ZENLIB_STANDARD
            (void)Source;
            (void)Destination;
            (void)OverWrite;
            return false;
        #endif
}

//---------------------------------------------------------------------------
bool File::Move(const Ztring &Source, const Ztring &Destination, bool OverWrite)
{
    if (OverWrite && Exists(Source))
        Delete(Destination);
        #ifdef ZENLIB_STANDARD
            return !std::rename(FileName_To_Native(Source).c_str(), FileName_To_Native(Destination).c_str());
        #endif
}

//---------------------------------------------------------------------------
bool File::Delete(const Ztring &File_Name)
{
        #ifdef ZENLIB_STANDARD
            return unlink(FileName_To_Native(File_Name).c_str())==0;
        #endif
}

//***************************************************************************
//
//***************************************************************************

} //namespace
