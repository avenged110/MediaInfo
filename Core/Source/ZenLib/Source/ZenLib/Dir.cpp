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
    #ifdef ZENLIB_STANDARD
        #undef WINDOWS
    #endif
        #include <sys/stat.h>
        #include <sys/types.h>
        #undef __TEXT //dirent include windows.h on Windows/Borland
        #include <dirent.h>
        #include <glob.h>
#include "ZenLib/Dir.h"
#include "ZenLib/File.h"
#include "ZenLib/FileName.h"
#include "ZenLib/OS_Utils.h"
//---------------------------------------------------------------------------

namespace ZenLib
{

//---------------------------------------------------------------------------
//Names for the wide functions of Windows, also without Unicode (UTF-8 text), with the extended-length prefix if needed (see FileName_To_Wide())

//---------------------------------------------------------------------------
// Directory name with a path separator at the end, "\" and "/" are path separators on Windows
// Without Unicode, in the bytes of the code page given as they are (see Ztring::To_Unicode()), the second byte of a character of a multibyte
// code page (e.g. "\" in cp932) is not a separator, UTF-8 text has no such byte

//---------------------------------------------------------------------------
// Pattern of the content of a directory

//---------------------------------------------------------------------------
// Debug
#ifdef ZENLIB_DEBUG
    #include <stdio.h>
    #include <windows.h>
    namespace ZenLib_Dir_Debug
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
    using namespace ZenLib_Dir_Debug;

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


//***************************************************************************
// Open/Close
//***************************************************************************

ZtringList Dir::GetAllFileNames(const Ztring &Dir_Name_, dirlist_t Options)
{
    ZENLIB_DEBUG1(     "Dir GetAllFileNames",
                        Debug+=", Dir_Name="; Debug+=Ztring(Dir_Name_).To_UTF8(); Debug+=", Options="; Debug +=Ztring::ToZtring(Options).To_UTF8())

    ZtringList ToReturn;
    Ztring Dir_Name=Dir_Name_;

            #if !defined(UNICODE)
                //UTF-8 text as the names of the list, also from the bytes of the string given as they are (see FileName_To_Native())
                Dir_Name=FileName_From_Native(FileName_To_Native(Dir_Name).c_str());
            #endif

            //A file?
            if (File::Exists(Dir_Name))
            {
               ToReturn.push_back(Dir_Name); //TODO
               return ToReturn;
            }

            //A dir?
            bool IsDir=Dir::Exists(Dir_Name);

            //open
            std::string Dir_Name_Native=FileName_To_Native(Dir_Name);
            DIR* Dir=IsDir?opendir(Dir_Name_Native.c_str()):NULL;
            if (Dir)
            {
                //This is a dir
                //Normalizing dir (the / at the end)
                if (Dir_Name.empty() || Dir_Name[Dir_Name.size()-1]!=__T('/'))
                {
                    Dir_Name+=__T('/');
                    Dir_Name_Native+='/';
                }

                struct dirent *DirEnt;
                while((DirEnt=readdir(Dir))!=NULL)
                {
                    //A file, with a name which gives the same bytes back with the directory (on macOS, they may depend on the existing files)
                    Ztring File_Name=FileName_From_Native(DirEnt->d_name);
                    if (File_Name.empty() || FileName_To_Native(Dir_Name+File_Name)!=Dir_Name_Native+DirEnt->d_name)
                        continue; //Can't be decoded to a name which can be opened (e.g. an overlong UTF-8 sequence decoded to "/")
                    if (!(Options&Include_Hidden) && File_Name[0]==__T('.'))
                        continue;

                    if (File_Name!=__T(".") && File_Name!=__T("..")) //Avoid . an ..
                    {
                        Ztring File_Name_Complete=Dir_Name+File_Name;
                        if (Exists(File_Name_Complete))
                        {
                            if (Options&Include_Dirs)
                                ToReturn.push_back(File_Name_Complete); //A dir
                            if (Options&Parse_SubDirs)
                                ToReturn+=GetAllFileNames(File_Name_Complete, Options); //A SubDir
                        }
                        else if (Options&Include_Files)
                            ToReturn.push_back(File_Name_Complete); //A file
                    }
                }

                //Close it
                closedir(Dir);
            }
            else if (IsDir)
                ToReturn.push_back(Dir_Name); //A directory which can not be read, listed with its name
            else
            {
                //A name with wildcards, only * and ? of the last path component being wildcards as with Windows (e.g. a folder name with brackets or ?)
                std::string Pattern;
                size_t LastComponent_Pos=Dir_Name_Native.rfind('/');
                LastComponent_Pos=(LastComponent_Pos==std::string::npos)?0:(LastComponent_Pos+1);
                for (size_t Pos=0; Pos<Dir_Name_Native.size(); Pos++)
                {
                    if (Dir_Name_Native[Pos]=='\\' || Dir_Name_Native[Pos]=='[' || (Pos<LastComponent_Pos && (Dir_Name_Native[Pos]=='*' || Dir_Name_Native[Pos]=='?')))
                        Pattern+='\\';
                    Pattern+=Dir_Name_Native[Pos];
                }

                glob_t globbuf;
                if (glob(Pattern.c_str(), 0, NULL, &globbuf)==0)
                {
                    for (size_t Pos=0; Pos<globbuf.gl_pathc; Pos++)
                    {
                        Ztring File_Name=FileName_From_Native(globbuf.gl_pathv[Pos]);
                        if (File_Name.empty() || FileName_To_Native(File_Name)!=globbuf.gl_pathv[Pos])
                            continue;
                        size_t Name_Pos=File_Name.rfind(__T('/'));
                        Name_Pos=(Name_Pos==Ztring::npos)?0:(Name_Pos+1);
                        if (File_Name[Name_Pos]==__T('.') && (!(Options&Include_Hidden) || !File_Name.compare(Name_Pos, Ztring::npos, __T(".")) || !File_Name.compare(Name_Pos, Ztring::npos, __T(".."))))
                            continue; //As the other branches: a pattern starting with "." also matches "." and "..", the directory and its parent, which would be listed again
                        if (Exists(File_Name))
                        {
                            if (Options&Include_Dirs)
                                ToReturn.push_back(File_Name); //A dir
                            if (Options&Parse_SubDirs)
                                ToReturn+=GetAllFileNames(File_Name, Options); //A SubDir
                        }
                        else if (Options&Include_Files)
                            ToReturn.push_back(File_Name); //A file
                    }
                    globfree(&globbuf);
                }
            }

    ZENLIB_DEBUG2(   "Dir GetAllFileNames",
                        Debug+=", files count="; Debug +=Ztring::ToZtring(ToReturn.size()).To_UTF8())

    return ToReturn;
}

//---------------------------------------------------------------------------
void Dir::ReleaseFileNames(const ZtringList &File_Names)
{
        (void)File_Names; //Nothing kept
}

//***************************************************************************
// Helpers
//***************************************************************************

//---------------------------------------------------------------------------
bool Dir::Exists(const Ztring &File_Name)
{
    ZENLIB_DEBUG1(     "Dir Exists",
                        Debug+=", Dir_Name="; Debug+=Ztring(File_Name).To_UTF8();)

            struct stat buffer;
            int         status;
            status=stat(FileName_To_Native(File_Name).c_str(), &buffer);
            return status==0 && S_ISDIR(buffer.st_mode);
}

//---------------------------------------------------------------------------
bool Dir::Create(const Ztring &File_Name)
{
    Ztring Parent=FileName::Path_Get(File_Name);

    if (Parent.length() && !Exists(Parent))
    {
        if (!Create(Parent))
            return false;
    }

            return mkdir(FileName_To_Native(File_Name).c_str(), 0700)==0;
}

//***************************************************************************
// GetAllFileNames
//***************************************************************************


//***************************************************************************
//
//***************************************************************************

} //namespace
