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

//---------------------------------------------------------------------------
        #include <cerrno>
        #include <unistd.h>
        #include <vector>
#include "ZenLib/OS_Utils.h"
//File names are UTF-8 whatever the locale on macOS and Android, also on other systems if ZENLIB_FILENAME_UTF8 is defined (e.g. tests)
#if !defined(ZENLIB_USEWX) && !defined(WINDOWS) && !defined(WSTRING_MISSING)
    #if defined(__APPLE__) || defined(__ANDROID__) || defined(ZENLIB_FILENAME_UTF8)
        #define ZENLIB_FILENAME_UTF8_SYSTEM
            #define ZENLIB_FILENAME_EXISTING //Volumes which keep the bytes of names created with another encoding, e.g. NFS or AFS
    #elif !defined(UNICODE)
        #define ZENLIB_FILENAME_EXISTING //Without Unicode, also the bytes of the string as they are given (see FileName_To_Native())
    #endif
    #if defined(ZENLIB_FILENAME_EXISTING)
        #include <algorithm>
        #include <cstring>
        #include <sys/stat.h>
        #include <vector>
    #endif
#endif
//---------------------------------------------------------------------------

namespace ZenLib
{

//***************************************************************************
// OS info
//***************************************************************************

//---------------------------------------------------------------------------
bool IsWin9X ()
{
    return false; //Hardcoded value because we don't support Win9x anymore
}

//***************************************************************************
// WinRT Helpers
//***************************************************************************


//***************************************************************************
// Shell
//***************************************************************************

void Shell_Execute(const Ztring &ToExecute)
{
            //Not supported
            (void)ToExecute;
}

//***************************************************************************
// File names
//***************************************************************************

//---------------------------------------------------------------------------
//File names are UTF-8 on macOS and Android, whatever the locale, and the
//bytes which are not valid UTF-8 are kept (see Ztring::From_Local()). On other
//Unix-like systems, they use the encoding of the locale, which is UTF-8 when
//the locale is ASCII, and the bytes which are not valid in it are kept.
//Without Unicode, the names are UTF-8 text as the other strings, converted
//the same way (with the bytes kept as Ztring::To_Unicode() decodes them).
#if defined(ZENLIB_FILENAME_UTF8_SYSTEM)
//---------------------------------------------------------------------------
//In Ztring.cpp
ZENLIB_INTERNAL const char* Local_Other();
ZENLIB_INTERNAL void From_UTF8_KeepBytes(std::wstring& ToReturn, const char* S);
ZENLIB_INTERNAL std::string To_UTF8_KeepBytes(const std::wstring& S);

//---------------------------------------------------------------------------
// Valid UTF-8 (no overlong sequence, no surrogate)
static bool FileName_IsUTF8(const char* S)
{
    for (const unsigned char* P=(const unsigned char*)S; *P;)
    {
        unsigned long Code;
        int More;
        if (*P<0x80)
            { Code=*P; More=0; }
        else if ((*P&0xE0)==0xC0)
            { Code=*P&0x1F; More=1; }
        else if ((*P&0xF0)==0xE0)
            { Code=*P&0x0F; More=2; }
        else if ((*P&0xF8)==0xF0)
            { Code=*P&0x07; More=3; }
        else
            return false;
        P++;
        for (int i=0; i<More; i++, P++)
        {
            if ((*P&0xC0)!=0x80)
                return false;
            Code=(Code<<6)|(*P&0x3F);
        }
        if ((More==1 && Code<0x80) || (More==2 && Code<0x800) || (More==3 && Code<0x10000) || Code>0x10FFFF || (Code>=0xD800 && Code<0xE000))
            return false;
    }
    return true;
}
#endif

#if defined(ZENLIB_FILENAME_EXISTING)
#if !defined(ZENLIB_FILENAME_UTF8_SYSTEM)
//---------------------------------------------------------------------------
//In Ztring.cpp
ZENLIB_INTERNAL const char* Local_Other();
#endif

//---------------------------------------------------------------------------
static bool FileName_IsASCII(const std::string& S)
{
    for (size_t Pos=0; Pos<S.size(); Pos++)
        if ((unsigned char)S[Pos]>=0x80)
            return false;
    return true;
}

//---------------------------------------------------------------------------
//APFS and HFS+ accept only UTF-8 names, but network volumes (e.g. NFS, AFS,
//SMB) keep the bytes of names created with another encoding. With a locale
//which is neither ASCII nor UTF-8, a path, or a part of it, may exist only
//with the bytes of this encoding, e.g. typed in a terminal using it: the first
//name is used if it exists, else for each part of the path the first name
//which exists, else the part of the first name (e.g. a new file)
//Without Unicode on the other systems, the bytes of the string as they are
//given are the other name (see FileName_To_Native())
static bool FileName_Exists(const std::string& Name)
{
    struct stat Stat;
    return !lstat(Name.c_str(), &Stat);
}

static std::string FileName_Existing(std::vector<std::string> Names)
{
    //Other names with the same parts (the separator is ASCII)
    for (size_t i=1; i<Names.size(); i++)
        if (Names[i]==Names[0] || std::count(Names[i].begin(), Names[i].end(), '/')!=std::count(Names[0].begin(), Names[0].end(), '/'))
            Names.erase(Names.begin()+i--);
    if (Names.size()==1 || FileName_Exists(Names[0]))
        return Names[0];

    std::vector<size_t> Starts(Names.size(), 0);
    std::string ToReturn;
    for (;;)
    {
        std::vector<std::string> Parts(Names.size());
        for (size_t i=0; i<Names.size(); i++)
        {
            size_t End=Names[i].find('/', Starts[i]);
            Parts[i]=Names[i].substr(Starts[i], End==std::string::npos?std::string::npos:End-Starts[i]);
            Starts[i]=End==std::string::npos?End:End+1;
        }
        size_t Chosen=0;
        if (!FileName_Exists(ToReturn+Parts[0]))
            for (size_t i=1; i<Parts.size(); i++)
                if (Parts[i]!=Parts[0] && FileName_Exists(ToReturn+Parts[i]))
                {
                    Chosen=i;
                    break;
                }
        ToReturn+=Parts[Chosen];
        if (Starts[0]==std::string::npos)
            return ToReturn;
        ToReturn+='/';
    }
}
#endif //ZENLIB_FILENAME_EXISTING

//---------------------------------------------------------------------------
std::string FileName_To_Native(const Ztring &File_Name)
{
    #if defined(ZENLIB_FILENAME_UTF8_SYSTEM)
        #ifdef UNICODE
            const std::wstring& Name=File_Name;
        #else
            std::wstring Name=File_Name.To_Unicode();
        #endif
        std::string ToReturn=To_UTF8_KeepBytes(Name);
        #if defined(ZENLIB_FILENAME_EXISTING)
            if (!FileName_IsASCII(ToReturn) && Local_Other())
            {
                //Also in the encoding of the locale, the name or its UTF-8 bytes (e.g. typed in a terminal using it, see FileName_From_Native())
                std::vector<std::string> Names;
                Names.push_back(ToReturn);
                #ifdef UNICODE
                    Names.push_back(To_UTF8_KeepBytes(Ztring().From_Local(ToReturn.c_str())));
                #else
                    Names.push_back(To_UTF8_KeepBytes(Ztring().From_Local(ToReturn.c_str()).To_Unicode()));
                #endif
                Names.push_back(File_Name.To_Local());
                ToReturn=FileName_Existing(Names);
            }
        #endif
        return ToReturn;
    #elif defined(ZENLIB_FILENAME_EXISTING)
        //Also the bytes of the string as they are given, if only this name exists: bytes of the encoding of the locale put in a Ztring without
        //From_Local() which are also valid UTF-8, so read as UTF-8 (the other bytes are kept, they give the same bytes back)
        std::string ToReturn=File_Name.To_Local();
        if (ToReturn!=File_Name && !FileName_IsASCII(File_Name) && Local_Other())
        {
            std::vector<std::string> Names;
            Names.push_back(ToReturn);
            Names.push_back(File_Name);
            ToReturn=FileName_Existing(Names);
        }
        return ToReturn;
    #else
        return File_Name.To_Local();
    #endif
}

//---------------------------------------------------------------------------
Ztring FileName_From_Native(const char* File_Name)
{
    if (!File_Name)
        return Ztring(); //As Ztring::From_Local(), e.g. getenv() of a variable which is not set

    #if defined(ZENLIB_FILENAME_UTF8_SYSTEM)
        //UTF-8, else with a locale which is neither ASCII nor UTF-8 its encoding (e.g. typed in a terminal using it), bytes which are not valid kept
        if (!FileName_IsUTF8(File_Name) && Local_Other())
            return Ztring().From_Local(File_Name);
        std::wstring ToReturn;
        From_UTF8_KeepBytes(ToReturn, File_Name);
        #ifdef UNICODE
            return ToReturn;
        #else
            return Ztring().From_Unicode(ToReturn);
        #endif
    #else
        return Ztring().From_Local(File_Name);
    #endif
}


//---------------------------------------------------------------------------
//Current folder (real path, on Windows the path as it was set), or the one of a drive ("C:") on Windows, empty if it is unknown
ZENLIB_INTERNAL Ztring CurrentFolder_Get(const Ztring &Drive)
{
            (void)Drive;
            std::vector<char> Folder(1024);
            while (!getcwd(&Folder[0], Folder.size()))
            {
                if (errno!=ERANGE || Folder.size()>=0x100000) //Some systems (e.g. FreeBSD) also give ERANGE for a folder longer than PATH_MAX
                    return Ztring();
                Folder.resize(Folder.size()*2);
            }
            return FileName_From_Native(&Folder[0]);
}




//***************************************************************************
// Directories
//***************************************************************************

//---------------------------------------------------------------------------
// Select directory code
// Extracted from TBffolder by Torsten Johann (t-johann@gmx.de)

Ztring Directory_Select_Caption;


} //namespace ZenLib
