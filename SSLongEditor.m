
#import "SSLongEditor.h"
#import "PCWConfig.h"

typedef NS_ENUM(NSInteger, SSETool) { SSEToolMove, SSEToolPen, SSEToolArrow, SSEToolRect, SSEToolHighlight, SSEToolMosaic, SSEToolText };

static UIImage *SSEIcon(NSString *name, CGFloat pt) {
    static NSDictionary *cache = nil; static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableDictionary *d = [NSMutableDictionary dictionary];
        NSDictionary *enc = @{@"move": @"iVBORw0KGgoAAAANSUhEUgAAAGAAAABgCAYAAADimHc4AAAABmJLR0QA/wD/AP+gvaeTAAAE70lEQVR4nO2dTWgdVRTH/ye1aaloix/BWj9A0FgpuvADBKEVbRURUUEwKysIRVzoSlBx6U60i9aFaCmUoriSahEEBVFLQaoVERGrVMGFKcZEa4UY+3MxiYlp5r37OnPm3pncH2Qz754zZ87/3Tlz79x3I2UymUwmk8lkMplMJpPpAMBK4FJgXexYlhXAJcAe4Hfm+RZ4LHZsnQdYD/xIOc/FjrHTAK/2SD7ADLA+dpwLGYodQM3c1ufzFZJuaSKQULomwKqANsPuUQxA1wSwgDa4RzEA58QOoAxgjaRbJY1ImpL0qZlN1eG6Bh/dBngcmFhUQP8EngdKv+XA8T5FGODBJq+ldQA7+iTwqR62vR5B53igyetpFcAQMN4ngSco6QXATwEC3N/0dfUitSJ8oaSL+7S5SFLZs3zrinBqAqyoaB9yPacrnqNWUhMg5BsslX+Lcw+oSGg8WQAnQntA2W0kC1CRZXcLSm0kHCpAFfueAgCrJN0haVRFTzsq6WMzcynebRXApQcAWyTtk3TZoo++BB4ys+/Cwgsn34LmDsJGSQd1ZvIl6QZJb1PMT9VKFmCeJyX1SvB1krYG+B+ILMA8VwXYjga0GYi2ClBWEKuMhKPkoq0CePSAENvan4RSEyDmSDjk3LWPIVITIOZIOMogrq0CeHyLowjgOhADVku6V8U8/+dm9lkfk6oj4RC6PxUBDEt6V9KdWpBU4A9JO8zsjRLTXIRr4qiKQcviizpP0n6gbAFVTAG6UYRn37lu7NHEJL3W47Og01SwT6oGePSAuwPaXF5yPFSAM6YMZuvNygDbzgsQsvSv7LyhAmxZ4tjmHn4X0nkBvJMgSTuBTf85g1FJuwNtkxLA4ymoyqNkqO0Vko4AR1Q8mdyksIW5UvnKiyq3r7MmNQFWD9B2WMXa0UHZJOnQwgOzb8GuDbDt/C3o6joDKeFZYGTRsRfU+13AHJ3pAVVrQBWulPQVsFfSCUn3SLo90LYVAlTpVU3NTY1Ievos7FoxEm6iCMeiFTXAezogJp0RwMO2CTojQNmFVF0d7U0rBGhiJByLVggQksSyNrkH1ECIAOeWHL+5zkAc6IwAQ8CehQcodjV52CGeOmnFQCz0Pv4ocKOkA5I2SBpT+IRaLFohwCC96vrZv7bQ+ZFw6nSmBrSVVgiQ1Lqbmvm7boceApx08JkKv9Xt0EOASQefqTBRt0MPAb528JkC/0hqxW/EDjr4TIFjZnaqbqe1C2BmP8ihWCXARx5OvV6AfOPkNyYHPJx6CbDfyW8sJiR96OHYS4AXJU07+Y7B62b2l4djFwFmf9b/nofvCExLesXLuedL8O2SZhz9N8UuMzvu5dxNADOblLTXy39D/KJi1Zwb7hNnwLj67wOXKveZ2TueJ2hiHc5dSmyftkB2eydfakAAM/tC0hPe56mZ9yWV7k/aSoCdAXt6psBhYG3sfLkAvBQ7u304BpwfO0+uAM8ApyMneim+Z7n8vxlgM3Aqbr7/x1uxc9I4wBrgg8iJnwK2xc5FVICthG26XSfTwMtA6svhmwMYoyiCnpwEduGw+V5nAK4B3gR+rSnp08AhYCz2tS1F0mt4gA2SHpG0TcWGeevU+6esMyr+3cnPkj6RtM/MDnvHWYWkBSgDuEDSWhVrSicljZvZeNyoMplMJpPJZDKZTCaTyfTnX2J2gbgIfhFTAAAAAElFTkSuQmCC", @"pen": @"iVBORw0KGgoAAAANSUhEUgAAAGAAAABgCAYAAADimHc4AAAABmJLR0QA/wD/AP+gvaeTAAAE7ElEQVR4nO2dS4tcRRiGn4ohGUUFjWi8IzpCUEFXggquBDUmarwhbt24cefC3+BKUXDlStFMVGRkMs7KCy4CXiLiBSWKlzAaMEFxMkbJ8Lqobuakp6fPOX3q2l3Pcqam+qv3q3qrTlX1GSgUCoVCoVAoFArThokdQCpIMsDNwG7gTuBSYCdwHnAMWAaOAAvAkjHmRKRQJwtJ50p6RtLPas5pSe9KuiN2/FkjaZ+koy2EH8Z+SRfHbktWSNoq6aWOwldZlnR77HZlgaQZSfMOxe+zKml37PYlTU/8RQ/iV5NQRsIwJG2TnTh987uknbHbmxSStks6GED8Pm/EbnMy9MR/OaD4fW6L3fboyNrOvKQ1dV9utmU+dvujUhG/z/uBE3Ba0o66OLeEECM0krYD7wB7Kj/eBfwbMIyzgLvqCk1cAiRtAw4A9wz86hLgUOBw7q0rMFEJ6In/Jmf2/Co3AivhIuL6ugITkwBJM2y0nUF2AJ+GiQiwu6kjmYjt6AY9v8oqcBy40mtQllPGmLNHFch+BLQUH+Ac4E9gzVtQ69TaXdYJGEP8PjcBH7uPaAO/1RXINgENPX8UtwLfuYtoKMt1BbJMQK/nz7FxqdmGGexx4x9OghrOh3UFskuAg55f5TLsee9JB3UN42BdgaxWQT3x36Zbzx/GYeyT8ozDOn8yxlxTVyibEeDIdjbjFux88LfDOl9oUiiLEeCx5w/yNXbL4qKO9fwC7DLGrNYVTH4EBBQf4AbgP7qvjp5uIn7yaOOWcij+kfSR7DlCWxpZT59kLUjW898C7osYxlfA+cBVDcvPA/uMMSGesv0he3sh5BnuKFZkD3NWasotytpl3ijc7YW2HJf0gaw9DbKkMcVPyoIUdsIdl2PAt8AscDnwHvCgMeZU1Ki6orRspwlrsrctOtlOEiNAaUy4bVkCHuja86MnYJrFh8gJmHbxIWICiviWKAko4q8TPAFF/DMJmoAi/kaCJaCIP5wgCSjib473BBTxR+M1AUX8erwlQOtXxO/29RkeWMRurAW7xu7lSFLrV8RzEn8Je5gS8jsE7hNQEd/FvZ1QBLWdKk4TIGkL8Bqw12W9nlkE7o+1n+96BDwHPOy4Tp9EsZ0qziZhSU8Ar7qqLwDBJ9xhOEmApCuAL4ELXNQXgGieP4grC3qFfMSP6vmDdE6A7BtCar+OmQjRPX+QThbUW/V8hn3VV+okYztVuo6APRTxO9E1AU85icIvyYoPHSxI0tXAj6R9wzqJpeYouoj3WMe/901yE+4wuiYgVZK2nSpjWZCka7EvMU2RbMSH8UfAo06jcEdSD1lNmKQEZOH5g7S2oETtJyvbqTLOCEht8s1WfBgvAY84j2J8shYfWlpQYvaTvfjQfgSkMvlmt9rZjBwTsEiGq53NaGxBkmaB7z3G0oQF4KFJER/ajYDYh+2vk/jGmlckfRHo24fDeL53+DOdSJqNJPwJSY/Hbr9PtjYsF8N+loAnjTFHI3x2Wiis/XwjKaWHvbgojP2sSVqQtFdT5vVNLMhnb/wE2A/MGWN+9fg5ydIkAa4v2h7G3p6eM8b84Lju7Kh9EJN0Evu63y70RT9gjEllLykJmoyAvxgvAUV0F6jdf5z7XNKzkq6LHffEIOlCSUeK6BHpJeFF2f9EtCLpUBG9UCgUCoVCoVAoFMbjf9JNZlUAbTQjAAAAAElFTkSuQmCC", @"arrow": @"iVBORw0KGgoAAAANSUhEUgAAAGAAAABgCAYAAADimHc4AAAABmJLR0QA/wD/AP+gvaeTAAAE40lEQVR4nO2czYvVZRTHP8fKhCkKlQSbhikIe7FFewlKXEWrKAr/gihoEQS2iBZBGwsqgrAgcJLSiN5LFzbIBBWEBKJjTurY6zjTtaLEUsdvi9+9cNF5uXPveZ7n3tv57GYYzvf8zpnzvJ3n94MgCIIgCIIgCIIgCIIgCIIgCPod8zIkaT3wCLAJWF3/9e/Ad8ABYB8wZmZ/eWkGdSQ9LOlfLc45SWOSnpB0Y2m/+wJJ61sM/lzsl/SkpMHSz9GzSHqlzeA3MyvpC0mPS1pV+pl6CklHHBLQzBlJOyXdJ+mK0s+Xmo4nYUl/ANc4+DIXvwE7gREz+zqRRlE8EvA3MODgy2IcBkaokvFjBr0seCTgKHCTgy+tcgH4EtgOvPW/X9ZK+tR5DljqfLGrPl9cXjoW7bDMwcYBBxvtsgJ4APgQOC7pOUm3FvRnyXgMQfcCHzv44skhqiHqDTObLu3MQngk4GqgBnTjknEWGKWavN8xszOF/bkEl7MgSWPABg9bCakBb9NlS1qPOQDgfSc7KVkFPAp8JWlc0hZ1wRGIVwUMA8e87GWkeUm7w8xO53bA8zh6P3Cnl70CnAJeBV42s6lcol5DEFTjay+zEngKmJS0TdKaHKKeFTAInMA3qSU5BTxoZntTirgFy8x+oup69QsrgQ8krUsp4v3f+qazvdIMAI+lFPBOwLtA1212OiRp69Q1AWb2J/CRp80u4EhK4ykmzH4ahmaB11MKpEjAbqpOVj/wopkdSingngAzO0fVRux1RoEtqUVSrdlHEtnNxThwv5mdTS2U7OxG0jhwSyr7CfkZ2GBmkznEUu5ae3EyPglsyhV8SFsBg8AkcFkqDWemgXvM7GBO0WQV0GNHEzMUCD6kPzjrhcl4BthYIviQuIEiaQCYAq5KqdMBjeAXu9mRtALqHab3Ump0QPHgQ56z+24chroi+JChhytpGdVq6IbUWi1SAzab2Z7SjkCGCjCzC8CO1DotUqPqdG2TlPM+67xkucVQvy6Y9FCrBRrBv7n+8w/A3WZ2rJxLmfq3ZjYOfJNDax4uDj7AEDBauhJyNtC3Z9RqZq7gNyiehGwXqVS9+/ULsDyXJgsHv5liw1G2CjCzGvBZLj1aDz4UrITcd3hyDUNLCX6DIknIepdT0nKq8/bVi/1tB7QT/GayDkdZK6DeYdqVUKLT4EPmSihxjTDVMOQR/AbZkpA9AfWXIw47m50BNuO7whoC9tav3iej1EVazypoNFP2AHdRvafgxTCwr/RmzR1J10s67/Ca6rSkOy6yPSTpqIPtZk6oD5Owu8OgXBL8JtuRhMWQ9FAHwZhW9YGohexHEhZC0gpJtTaCMCXp9hY1hiVNOiZAko5LGkodnyxIejZV8Js0UlTChKS1qeKSDUnXqfreQyv8Kum2NnVSVMK3qnb2vY2k11p42IPqcD2eKAlPO4WhHJLWaOG54HNJ1zppeSdhwsOv4kjaKOn0RQ93XtLzci5z5yT84+lbUSStk/SSpE8kvaA2x/sWtbySMJnKx77HKQlbSz9HT9NhEr6X1K1XLnsHtbdPOCmpF18+6U6WWAnTWuJmMGiBeiUs9hHaKc1zABg4IGmtqh3uXExI8ui2BQsh6UpJz6iaF86qOgHdqupdhyAIgiAIgiAIgiAIgiAIgiAIgiXzH9rLYTAH6CEFAAAAAElFTkSuQmCC", @"rect": @"iVBORw0KGgoAAAANSUhEUgAAAGAAAABgCAYAAADimHc4AAAABmJLR0QA/wD/AP+gvaeTAAAC6klEQVR4nO2cy04UURRF1xVjNAYTRBOdGAj8AMwZ+xjpT/EjxkfiB+hHqMyVgTrRgQ0+YjTSeBx0O4CE1LE51adPs1fSs0Oxbu8uqlPc2iCEEEIIIYQ4a7RJfsjMrgN3gQ1gDVgav64CF4FF4HzHYYbAd+AXsAfsj1+7wA7wvLX2eRK/6r4nYmarZvbEzIbWP0Mze2xmK2fFt2sxW2Y2mMJCjjMws6159XX9CTKzVeAlo1M2gz1gs7X23jNcyfec84Db5C2G8e/e/o/5Mr6dZ4CZXQM+0n2R6ptD4EbXha6ar+cMuEf+YgAWgNuOuVK+ngA2Tu8SxqZjppSvJ4C1AJEo1h0zpXw9AWRezI6z5Jgp5VstAI9LKV9PAJ5P3bTwuJTy9QSwGCASxRXHTClfTwCz8JXuHwuOmVK+ngAmumPaE3Pn61mQ93bFNJg737lbkHNmWiiAZEICED3iCeBP7xZ+PC6lfBVAvyiAZEICsACRKDxvbilfTwDDAJEoDh0zpXw9AXwLEIniq2OmlK8ngL0AkSg8LqV8PQHsB4hE4XEp5VstgC+OmVK+ngB2A0SieOOYKeXrCWAnQCQKj0spX8/GrGXgE/n/6BgCNx0bs0r5dp4BrbUB8CzK6hQ89Wz/LufrOZKNtly/Im/HwYDRZtcPnuFKvq7b0a21d8B9cr5jD4AH3jcf6vm6MbMVM3tkZgdT2Gd/YGYPzezWPPtO+ojSMnCH0d7HdY4+8nMJuABc7jjMD+A38JOjj/y8BV4DL1prIZ/gar5CCCGEEEKI+UZdETPoeyJWrHuhmm/XYkp0L1TzVVdEP6grgiK+6oroD3VFJKOuiBlAXRHJqCsiGXVFJKOuiGTUFZGMuiKSUVdEMnpSPhkFkIwCSEZdEbOOnpTvF1UVJKMAklFXRDLqikhGXRHJqCsiGXVFJKOuiGTUFZGMuiKSUVdEIuqKSEZdERTwVVdEPOqKqOSrrogZ9BVCCCGEEELMN38BNDXlm299a5MAAAAASUVORK5CYII=", @"highlight": @"iVBORw0KGgoAAAANSUhEUgAAAGAAAABgCAYAAADimHc4AAAABmJLR0QA/wD/AP+gvaeTAAAD/UlEQVR4nO3dS4gcRRzH8V9FMUZEfCCIDyS7EoywYggqYg5BEA9qclHiyYMi6EXvKjgeEryKePAFigc9iAhiwEQNqyGnEKKHCGGNGIiviw+iGLPZr4fegThmxu3tx696+v+5d8+/flVT1TPdUyOFEEIIIYQQQgghhL5I7gLaBqyTtEXSpZIWJB1OKeGtqgeABDwM/My/HQLucNc31YDLgX2MdwZ4DujdjNA4YD3w9YTwz/YWcIG75qkB3AT8sMLwh3YDF7pr7zzgRuD7kuEPfUyxWIfVAOaAn1YZ/tBe4CJ3WzoH2Ej5aWecz4GL3W3qjJrDH5qPTlgBimln9Bq/LnuJNWE8mhn5o/YQV0f/RbMjf9RuYK27zdmgnZE/6l3iE7Mt/KGd7vZb0e60M849dbSlc28lYKOkzyRdZS5lQdJcSumvKidZU1MxrQDmJM3LH74k3SBpW9WTdKYDlsP/VNKV7lrOsqnqCTrRAZmGL0mVph+pAx2QcfhSsRZVknUHAPdKOqg8w9+TUvqi6kmyvQoCtkt6X3kOkpOSNqWUFqqeKMfG5R7+oqSH6gg/S8D9FDfJc/W4O6PGABuA390JT/C0O6PGANcBJ9wJT/CMO6PGAOuAg+6EJxi4M2oU8Lo74QkG7nwaBdwJLLlTHuMFdz6NAtYAh90pjzFw59M44AF3ymNM98gfIs+Ftzfh3+dO+hwG7lxaA+x3pz2iHyNfkoCt7rRH9Cd8SaJ4+jgXvQv/FvK57u9X+JIEfOBOfdnAnUXrgG3u1Jf1b+RLEqv/xUqddrlzsAB2upMH9rtzsKC4y+VeeLMMv/Gb8sBtkg5IOq/p15pgPqW01fj6YzV60xuYlfSevOHvyzX8RgHXA9865xzgWXcOFsAscNwY/CngUXcOFhmEfwLY4s7BAu+0cxp4EbjEnYMFvpF/GngT2ODOwAaYMYR/CngNmHG33wq4BjjWYvAnKaaaa91tt6PYCOlIS8H/AgyAK9ztzgawq4Xgl4CPgBx+F1a78ysef0TSGTX3Sfe4pLtTSkcbOn/3ATdTPFr4R80j/xPiF+krB1wGPEn1J92WgJfc7ek0YDPwMsXCWTb8p9z1Tw1gLfAg8CGw+D/hLwKPuWueWhTbRz4PLJwj/D+BHe4aHSyLHHC7pO2SZiV9J+mVlNI3jlpCCCGEEEIIoW3ZfttI8U3oDkl3qfi/l1z9LelLSa+mlH4re3DOHfCGpEfcdZRwTNLmlNKvZQ7KcT+e4daUXQpfkmYkld7KJssOkLTeXcAqla471w44pBp2JDQ4UPaALDsgpfSjpCfUrU54R9LbZQ/KdhGWJOBqSbdKyvmvpZB0NKX0lbuQEEIIIYQQQggr8A9/8MRhJAZynwAAAABJRU5ErkJggg==", @"mosaic": @"iVBORw0KGgoAAAANSUhEUgAAAGAAAABgCAYAAADimHc4AAAABmJLR0QA/wD/AP+gvaeTAAAEUklEQVR4nO2dz29VRRTHP0OLSItsiLTAFtFEIiCBDdGlNMACXOiGJXv+CRcibHQLf4G6UyllB0FXhZDwI/zagq0uq68q8MbFjDGU93rOzJ3bC2/OJ2n60szMPe98e+78uHPngGEYhmEYhmEYteHavoD3fhx4F9gJ7ACmgO3ANLAF2BPtGAfWxc/PgT8GNDcJvCFc8h/gzyF1xwEP9IFn8fNt4DdgAXgCLAKPgUfAfefcM903zaO4AN77SeAIMENw7m5gQ+nrrBF/AXeAm8AlYNY5N0jcbIoI4L13wFHgFPAJsLFEu68gy8AccAG46JzzTRtsLID3/iPgG2Bv07ZeM24Ap51z15o0si63ovd+3Ht/FrhCfc4H+BC46r0/E/u5LLIiwHs/AXxLuO0Y8CPwuXOul1oxWQDv/RjwPXA8te6I8xNwPHXUlHML+hJz/iCOAl+kVkqKgNjhXkmtVxF94GPn3M/aCmpHxqHmdWBfhmE1cR04oB2iptyCjmHO17CfMAlVkSLAqXRbqkXtK9UtyHu/ibBeMqoz3NL0gK2aZQttBBzBnJ/CBHBYU1ArgKox4wVU/YBWAOt801Etz4h9QFznWALebGpRZSwDm6WZsSYC3sOcn8NGYJdUSCPAzua2VMs7UgGNANsLGFIr01IBjQDbChhSK6LvTIB2KRIBWwsYUitTUgGLgHYR+0/NPGAJ2FTEnPpYcs5tXq2AJgKyHzgbsu80AowVMKRWRN9pBMjeumKUEcCe/+Yj+k4jQKubU0ecp1IBjQBFN6NWxqAd3i9gfUC7iL4zAdrFBOiYIgLYKCgfi4COMQE6xgToGBOgY0yAjikigNEiGgH6rVsxuoi+MwHaxQToGBOgY0yAjikiQOPzECrGIqBjTICOMQE6pogAkwUMqRVxR6HtjGuX9VIBGwW1i+g76wPa5blUQCOA2IgxlCIC2M64fETfaQS4V8CQWrkrFdAI8KSAIbUi+k4jwGIBQ2pF9J1GgF8LGFIrC1IBjQBiI8ZQxH9ei4B2KRIBDwoYUiui7zSvqY4RjquxE7PSWAbecs6tOhkTIyA2II5njZe4JTkf9BuzbjY0pkZUPtMKcKmBIbUyqymkPbZyAvidcBqgIdMD3tacpq6KgNjQ5aZWVcSs9ij7lM25FzKNqZHz2oKph3fPEzJHGMOZBw4WP7w7Nngae0K2Gn1CXhn1Y9yk9wNiwppzqVZVxBnn3C8pFXJTmHwHnEitO+KsTQqTOLs7SUhcYwR+AD7LybqX9YpSHGKdAL6i7j6hT8ip82lOBiUok8jtEPA1IXNETcwTOtyke/5KSqYynCFkjphhdGfMPcKyzHlg7pVIZbiSuGwxE3/2Ae/z+i5lLxOyrd4g5JCcy73VDGMt0tmO8X862//S2E4TDjWdAj6IdqxHTme7ATm6esDfA/6+Mp3t0/j7LiF97SLhCdYC4SngQ+CBZknZMAzDMAzDMAwjhX8BAUv0GBh+Je0AAAAASUVORK5CYII=", @"text": @"iVBORw0KGgoAAAANSUhEUgAAAGAAAABgCAYAAADimHc4AAAABmJLR0QA/wD/AP+gvaeTAAADbElEQVR4nO2dPWsVQRSGnyMhoOAnfoCNWElMLX6V/gq1EFsrC4OCvyDYWFgLgooWiqil2IhaaCuKhcbKIoZE1BQaPRb3IkLiHXd2Z8/de9+nCWSYc3bOszO7c/eyF4QQQgghhBDjhjUZzN0ngSPAUWA/sAfYCWwBJvp/G81ZAAeWgBVgEZgHPgCvgKfAMzP70VSyRorh7ruAGeA0sK2JmEPMAnAVuGRm83WD1Rbg7ieBK/TO7nFiEThjZrfqBFlXp7O7nweuM37FB9gK3HT3mTpBsmeAu58AbtRJPiI4cNzMbud0zhLQX/PfMJ5n/losAvtyrgm5S9AMKv7fbAXO5XSsPAP6t5ofGf27narMA7vNbKVKp4mMREdJF38OuAa8BN7Ru3X7DiyZmWfk/IO7D+xvZrXu7Nzd6M3uSWA7sBc4AJyit6/5FzuAw8CTOvn/5wAv+mDeu/vmgvkHUjDvFnf/kEh/oWrcnGvA/kT7NTP7nBF3qDGzJXqzehDTVePmCBg0DaG37IwqLxLtqdqsIkfAzkT7XEbMrjCXaE/VZhU5AlLre+3PR4aYhUR75WtfjoANifZvGTG7QmpsqdqsIkfAZKL9e0bMrpAaW6o2q8gRkNo7/MyI2RVSm6zK+6ocAamNzq+MmF0hNbbK9SwhYJRJbfQq16bW84A1j6DmRw1DzvALGGVKnFwSEIwEBCMBweQIWBzQ9in3QDpEo+PPEXB3QNudjHhdI3b87r7d3V+v8TDilbsXf0wZ9UDmr/yNjj/3WxGbgLPAsf6/HgGXzexLTryKuYs+kvzPY2hs/J3b1Q6DgCbRXVAwEhCMBAQjAcFIQDASEIwEBCMBwUhAMBIQjAQEIwHBSEAwEhCMBAQjAcFIQDASEIwEBCMBwUhAMBIQjAQEIwHBSEAwEhCMBAQjAcFIQDASEIwEBCMBwUhAMBIQjAQEIwHBSEAwEhCMBAQjAcFIQDASEIwEBNOKAHefdveH7r6cettJ3beh1I3fP8YH7j7VRm3aeLPINPAM2FQ6V8N8Bg6Z2ZuSSdqYAbN0r/jQexH3bOkkbcyAZWB96TyF+GpmG0smaGMGjPKLXGvThoDHLeQoxaPSCdpYgqaA52T8uEEwS8BBM3tbMknxGWBmr4FDwH268eMOX4F7tFB8IYQQQgghxHjyG4iQ7OJzTDJLAAAAAElFTkSuQmCC", @"undo": @"iVBORw0KGgoAAAANSUhEUgAAAGAAAABgCAYAAADimHc4AAAABmJLR0QA/wD/AP+gvaeTAAADeUlEQVR4nO3cvWsUQRgG8GdUEkVJsFCiZUBE/EBR7GIrWoqCIPkDNFhYaiGoYNInlZVi5VcEhaidNqk0Em200aTQ6IGoMREN6GOxK35l9m7ndu91554fLAdzd7Pvvu/t7N7e7AEiIiIiIiIiIiISD5KdJIdIzqTLEMkO67jaQpr8Mf5r0Dq26JHsIHlrkeST5Bvr+KJWJ/kk+co6xmhlDDu/O28dZ5QaTP4YyU7rWKPTwLBDkndJLreONTpKviEl35CSb0jJN6TkF8OFvInJKeRNAPsyXvYQwFYAVTjdnAMwny4fALwDMA3gCYBxABPOOZax4mWB7zuDeJIPAKvSxWea5AUAI8652SJXHLoHzADo8Tz9CMBmADEOPTUAA86560V1uKSojv4SVNgKWAvgGskRkkuL6DC0ABczntsJ4CmAr4F9V8EAgCtFFEEH4eaMOOeOm6w5ptNQkt0ke0j2ktxN8jDJsyQn6mwfSR6wDDyaIviQ7CP5LGP73pLssgywHYrQTfJ+xvadtA6wXYrg2xNekrQ982uTIvRlbNsO6/japQi+A/NASH+FfhFzzi0AOATgTsbL9gIYZXV/khzztG9raRRZ2NjvwpWcF0TyiGd77lnH9ocGhqNKzgsiucuzPY9D+ivrWtDP4egggNuel3wra90l++hpXxnSWWkFAOoeEy6Vue4SzXnasy5n20qPCYMkX6fLICs6OZdkl2cI+hTSX6yXjUvD5OztyyJPLTjncp/ZlToEReq7pz3ow6wC5Of7bVgFaBHfHhCUSxUgP+0BMVEB8vN90oPmDakA+fly5js2BHUmftoDjPlypgK0iO/b7kJIZypAfr6LbkHXglSA/HyXnX1XSTOpAPl1e9rnQzpTAfLb6GmvhXSmAuS3ydM+FdKZCpDffk/7ZEujaEck92RMMrCfmBUzJlMTn3uS/4LWUxNjlib/Qcan33ZybszSYcf3ySebnJ4eepdkVEiuRnJT4QoAawD0AtiC5IC7vc7bjzZz56RJAZhMSTkHoB/AOosYCjLsnBu1DiI3Jn/aV3VXaXWTXrOY/F3Zeot1F2QYwAnnXNPTK3UMyKcG4Jhz7kZRHVp9E75stN5QUwBOAdhQZPIBuz3gdPrYj/9jKJoF8Dld3uPXn3VMAhh3zgVNPRcREREREREREREREREREREREREDPwCUxP70WA6IJAAAAABJRU5ErkJggg==", @"close": @"iVBORw0KGgoAAAANSUhEUgAAAGAAAABgCAYAAADimHc4AAAABmJLR0QA/wD/AP+gvaeTAAAFTElEQVR4nO2dyY9VRRSHv9MmMiji2DJEQNQGFQXihihKkBYWipA47IwLEom4wBj/CUWN6Iqt7jRCFBwisYkhulVUQIaG2IxGBFpwXPTPRT0jTaBv1b11u/q9W1/y0puq807/TureqlenTkEmk8lkMplMJpNpGpbagZGQ1A0sBOZc8OkGrgKua/0F+B040/r7M7Af+BHYB3xjZr+Mruf+jKkASJoIPAI8DCwF5lHdRwHfAzuAPmC7mf1Z0WbnIKlL0mJJmyQNqn4GJb0jaaWkK1L//8mQNF7SOkmHRkH0y9Ev6XlJ41LrMWpImijpZUnHEwp/McclvST3COxc5Ib94aRSj8wRSU+m1ik6kmZJ2ppY3BA+lDQjtW5RkLRa0unEgpZhUNLTqfUrjaRxkjYmFjEGm1TjS7qWdYCkG4BtwKI67CfgK+BxMzsd23D0AEiaBnwG3BPbdmL2AivM7EhMo1EDIGku8DlwS0y7Y4gBYLmZ7YtlMFoAJE3HDdWZsWyOUY4BD5jZTzGMdcUw0nrmb6fzxQeYDnwi6foYxioHoDVD2AbcWd2dtuEuYGuM2VGMEfA6nTPbCeF+4NWqRiq9A+SW7e9XdaLNecLMNpftXDoAkmYB3wKTy9roEM4CC8q+lKs8gt4iiw9wLbCxbOdSAZC0GlhZ9ks7kFWSSukR/AiS+818D82YcoZwGLg7dLuzzAh4gSz+pbgVWBvaKWgEtOa9h4BpoV/UEE4As83sL98OoSNgDVn8kZgKPBvSwXsESOoCDuKGWuby9AN3mJl8GoeMgCVk8X24DXjQt3FIAJ4J96WxeGvl9QiSNAH3gskLLz9+A6b4TEl9R8BysvghXINLryzENwBexjLDWOrTyDcAXsYyw1jm06jwHSCXIn7Sp21mGEPAzWZ2aqRGPiNgIVn8MnQBC3waFTGnui+NpVC7HIB6iRKAngiONJUoAZgSwZGmUqidTwAmRXCkqRRqlwNQL1ECcHUER5pKlABkasQnAOdr96JzOVfUwCcAhUYylyUHIDFRAnAygiNNpVA7nwDsj+BIUyk8SeMTgGjHcRpIDkBiCrXz2ZC5CVeDJ+8JhDEEdJvZryM1KhwBrWJHP8TyqkHsKhIf/FfCfRWdaSJemuUA1IeXZjkxqx4GganRErNahj6o6lWDeM/3oEbIr6HvlnSmiXhrFZqefgCYXcajBnEQ6Imenm5mQ8BrZb1qEBt8xYd8RCk2R4Hbzexv3w5BO2Itw2+EetUgNoSID+WPqe4GZoX27XD6gXkhB/SgxJ6wmf0BrAvt1wDWh4oPJTflzexT4KMyfTuULWb2cZmOVYp1zAB24WolNJkzwPyyteRKp6WY2QDuMJr3lKsDEbCmSiG/SnlBZrYNeLuKjTbnTTPbUsVA5U2W1tqgD1dBqknsBHrN7J8qRqLsckmaDHwJzI9hrw3YDTwUo5BrLlsZzlFc2cqBGMai5Yaa2TFgBa64aacyACyLJT5ETs5tVZRdBHwX0+4YYQ+w2Myi5klFz442sxO4c8Vfx7adkJ048aPWjYaa0tNbL6clwCu09zpBuOKEvWZ2JrUzpZC0Su17gcNTqfWLgqSZcteCtAubJXVeBXhJjynttVVF9Et6NLVOtSJpgqQXJR1Nq/UwjkhaL2l8an1GDbk7ZtZKOphQ+AOSnpN0ZWo9kiLpPrkLf06Nguhn5a4y7JWUPOE4uQMXIvcIWNb6LAXupfpUeQi3b7ED+ALoK7NzVRdjKgAXI+lGXLmcHmAu/19nOwm3EfTfGebzuCrm57j0dbaFWcqZTCaTyWQymUwmM1r8CxSCPygvpIsmAAAAAElFTkSuQmCC", @"done": @"iVBORw0KGgoAAAANSUhEUgAAAGAAAABgCAYAAADimHc4AAAABmJLR0QA/wD/AP+gvaeTAAABW0lEQVR4nO3bQU7DMBBAUa9aNr027XkQqhAX6CVgieAS6LPxogqhdVPbI5z/pOwn39UskjQlSZIkSZIkSZIkSZIkSZJ6A7bAAfjM1wHYRM+1Cjn+kd/20bMND9gATzPxAb6i5xvalfgAH9EzDuvC2jn3GD3nkArjH4Ft9KzDKVg7AC/AQ/SswzF+IOMHMn4g4wcyfiDjBzJ+IOMHMn4g4wcyfiDjBzJ+IOMHMn4g4wdadfx889PvZrq9slt1/JRSysGnurw3XX38lFLKv/ruN2787MIBNAtg/DPA/kqIquvI+BN0/JbG+H/oEcb4V7QMZPxCLUIZ/0Y1gxl/oRrhjH+newIav5IlIY1f2S1Bjd9IYdhX4Nn4jRQegvFbouyxxRz/FlTLgkMwfm2UryPXTisFh2D81vI6ep+J/+ba6QTYASfgO18nYBc9lyRJkiRJkiRJkiRJkiTpH/oBhVF+MFu9XAkAAAAASUVORK5CYII="};
        for (NSString *k in enc) {
            NSData *data = [[NSData alloc] initWithBase64EncodedString:enc[k] options:0];
            UIImage *im = [UIImage imageWithData:data];
            if (im) d[k] = im;
        }
        cache = d;
    });
    UIImage *im = cache[name]; if (!im) return nil;
    CGFloat s = im.size.width / MAX(1.0, pt);
    return [[UIImage imageWithCGImage:im.CGImage scale:s orientation:UIImageOrientationUp]
            imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}

@interface SSEAnnotation : NSObject
@property(nonatomic) SSETool tool;
@property(nonatomic,strong) UIColor *color;
@property(nonatomic) CGFloat width; // image pixels
@property(nonatomic,strong) NSMutableArray<NSValue *> *points; // image coords
@property(nonatomic) CGRect rect;
@property(nonatomic,copy) NSString *text;
@end
@implementation SSEAnnotation
- (instancetype)init { if ((self=[super init])) _points=[NSMutableArray array]; return self; }
@end

@interface SSECanvasView : UIView
@property(nonatomic,strong) UIImage *image;
@property(nonatomic,strong) NSMutableArray<SSEAnnotation *> *annotations;
@property(nonatomic,strong) SSEAnnotation *current;
@end
@implementation SSECanvasView
- (instancetype)initWithFrame:(CGRect)f { if((self=[super initWithFrame:f])){ _annotations=[NSMutableArray array]; self.backgroundColor=UIColor.whiteColor; } return self; }
- (CGFloat)scaleX { return self.image ? (CGFloat)CGImageGetWidth(self.image.CGImage)/MAX(1.0,self.bounds.size.width) : 1; }
- (void)drawRect:(CGRect)r {
    [self.image drawInRect:self.bounds];
    CGFloat sx=[self scaleX];
    NSMutableArray *all=[self.annotations mutableCopy];
    if (self.current) [all addObject:self.current];
    CGContextRef ctx=UIGraphicsGetCurrentContext();
    for (SSEAnnotation *a in all) {
        CGContextSaveGState(ctx);
        CGContextScaleCTM(ctx, 1.0/sx, 1.0/sx);
        [self drawAnnotation:a ctx:ctx];
        CGContextRestoreGState(ctx);
    }
}
- (void)drawAnnotation:(SSEAnnotation *)a ctx:(CGContextRef)ctx {
    switch (a.tool) {
        case SSEToolPen: case SSEToolHighlight: {
            if (a.points.count<2) return;
            CGContextSetStrokeColorWithColor(ctx, [a.color colorWithAlphaComponent:a.tool==SSEToolHighlight?0.35:1].CGColor);
            CGContextSetLineWidth(ctx, a.width); CGContextSetLineCap(ctx,kCGLineCapRound); CGContextSetLineJoin(ctx,kCGLineJoinRound);
            CGContextBeginPath(ctx);
            CGPoint p0=a.points[0].CGPointValue; CGContextMoveToPoint(ctx,p0.x,p0.y);
            for (NSValue *v in a.points) CGContextAddLineToPoint(ctx,v.CGPointValue.x,v.CGPointValue.y);
            CGContextStrokePath(ctx); break; }
        case SSEToolArrow: {
            if (a.points.count<2) return;
            CGPoint s=a.points.firstObject.CGPointValue, e=a.points.lastObject.CGPointValue;
            CGContextSetStrokeColorWithColor(ctx,a.color.CGColor); CGContextSetFillColorWithColor(ctx,a.color.CGColor);
            CGContextSetLineWidth(ctx,a.width); CGContextSetLineCap(ctx,kCGLineCapRound);
            CGContextBeginPath(ctx); CGContextMoveToPoint(ctx,s.x,s.y); CGContextAddLineToPoint(ctx,e.x,e.y); CGContextStrokePath(ctx);
            CGFloat ang=atan2(e.y-s.y,e.x-s.x), head=a.width*4.5;
            CGContextBeginPath(ctx); CGContextMoveToPoint(ctx,e.x,e.y);
            CGContextAddLineToPoint(ctx,e.x-head*cos(ang-0.45),e.y-head*sin(ang-0.45));
            CGContextAddLineToPoint(ctx,e.x-head*cos(ang+0.45),e.y-head*sin(ang+0.45));
            CGContextClosePath(ctx); CGContextFillPath(ctx); break; }
        case SSEToolRect: {
            CGContextSetStrokeColorWithColor(ctx,a.color.CGColor); CGContextSetLineWidth(ctx,a.width);
            CGFloat rad=a.width*1.2;
            CGContextAddPath(ctx,[UIBezierPath bezierPathWithRoundedRect:a.rect cornerRadius:rad].CGPath);
            CGContextStrokePath(ctx); break; }
        case SSEToolMosaic: {
            // 像素化打码：把区域降采样再放大（最近邻）
            CGRect rect=CGRectIntersection(a.rect, CGRectMake(0,0,CGImageGetWidth(self.image.CGImage),CGImageGetHeight(self.image.CGImage)));
            if (CGRectIsEmpty(rect)) return;
            CGImageRef crop=CGImageCreateWithImageInRect(self.image.CGImage,rect);
            if (!crop) return;
            CGFloat cell=MAX(12.0,a.width*2.0);
            size_t sw=MAX(1,(size_t)(rect.size.width/cell)), sh=MAX(1,(size_t)(rect.size.height/cell));
            CGColorSpaceRef cs=CGColorSpaceCreateDeviceRGB();
            CGContextRef small=CGBitmapContextCreate(NULL,sw,sh,8,0,cs,kCGImageAlphaPremultipliedLast);
            CGColorSpaceRelease(cs);
            if (small) {
                CGContextDrawImage(small,CGRectMake(0,0,sw,sh),crop);
                CGImageRef tiny=CGBitmapContextCreateImage(small);
                CGContextRelease(small);
                if (tiny) { CGContextSetInterpolationQuality(ctx,kCGInterpolationNone);
                    CGContextSaveGState(ctx); CGContextTranslateCTM(ctx,0,rect.origin.y*2+rect.size.height); CGContextScaleCTM(ctx,1,-1);
                    CGContextDrawImage(ctx,rect,tiny); CGContextRestoreGState(ctx); CGImageRelease(tiny); }
            }
            CGImageRelease(crop); break; }
        case SSEToolText: {
            if (!a.text.length) return;
            CGFloat fs=a.width*6.0;
            NSDictionary *attrs=@{NSFontAttributeName:[UIFont systemFontOfSize:fs weight:UIFontWeightSemibold],
                                  NSForegroundColorAttributeName:a.color};
            [a.text drawInRect:a.rect withAttributes:attrs]; break; }
        default: break;
    }
}
- (UIImage *)renderedImage {
    size_t w=CGImageGetWidth(self.image.CGImage), h=CGImageGetHeight(self.image.CGImage);
    UIGraphicsImageRendererFormat *fmt=[UIGraphicsImageRendererFormat defaultFormat];
    fmt.scale=1; fmt.opaque=NO;
    return [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(w,h) format:fmt]
        imageWithActions:^(UIGraphicsImageRendererContext *c){
            [self.image drawInRect:CGRectMake(0,0,w,h)];
            for (SSEAnnotation *a in self.annotations) [self drawAnnotation:a ctx:c.CGContext];
        }];
}
@end

@interface SSEditorController : UIViewController <UIScrollViewDelegate, UITextFieldDelegate>
@property(nonatomic,strong) UIImage *image;
@property(nonatomic,copy) void (^completion)(UIImage *);
@end

@implementation SSEditorController {
    UIScrollView *_scroll; SSECanvasView *_canvas;
    SSETool _tool; UIColor *_color; CGFloat _widthPt;
    NSArray<UIButton *> *_toolButtons; NSArray<UIView *> *_toolTiles;
    UIView *_colorBar; UISlider *_widthSlider;
    CGPoint _startImg; BOOL _drawing;
}
- (NSArray *)toolDefs {
    return @[@[@"move",@"移动",[UIColor colorWithRed:0.35 green:0.55 blue:1 alpha:1]],
             @[@"pen",@"画笔",[UIColor colorWithRed:0.95 green:0.35 blue:0.35 alpha:1]],
             @[@"arrow",@"箭头",[UIColor colorWithRed:0.77 green:0 blue:0 alpha:1]],
             @[@"rect",@"方框",[UIColor colorWithRed:0.15 green:0.45 blue:0.95 alpha:1]],
             @[@"highlight",@"高亮",[UIColor colorWithRed:0.95 green:0.65 blue:0.1 alpha:1]],
             @[@"mosaic",@"打码",[UIColor colorWithRed:0.55 green:0.4 blue:0.9 alpha:1]],
             @[@"text",@"文字",[UIColor colorWithRed:0.1 green:0.7 blue:0.55 alpha:1]]];
}
- (void)viewDidLoad {
    [super viewDidLoad];
    _tool=SSEToolMove; _color=[UIColor colorWithRed:0.95 green:0.25 blue:0.25 alpha:1]; _widthPt=4;
    self.view.backgroundColor=[UIColor colorWithWhite:0.08 alpha:1];
    _scroll=[UIScrollView new]; _scroll.delegate=self;
    _scroll.minimumZoomScale=1; _scroll.maximumZoomScale=8;
    _scroll.showsVerticalScrollIndicator=NO; _scroll.showsHorizontalScrollIndicator=NO;
    _scroll.backgroundColor=self.view.backgroundColor;
    [self.view addSubview:_scroll];
    _canvas=[[SSECanvasView alloc] initWithFrame:CGRectZero];
    _canvas.image=self.image;
    [_scroll addSubview:_canvas];
    UIPanGestureRecognizer *draw=[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(drawPan:)];
    draw.minimumNumberOfTouches=1; draw.maximumNumberOfTouches=1;
    [_canvas addGestureRecognizer:draw];
    UITapGestureRecognizer *tap=[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(canvasTap:)];
    [_canvas addGestureRecognizer:tap];
    [self buildTopBar]; [self buildColorBar]; [self buildToolBar];
    [self selectTool:0];
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect b=self.view.bounds; UIEdgeInsets safe=self.view.safeAreaInsets;
    CGFloat topH=safe.top+52, toolH=86+safe.bottom, colorH=48;
    _scroll.frame=CGRectMake(0,topH,b.size.width,b.size.height-topH-toolH-colorH);
    CGFloat iw=CGImageGetWidth(self.image.CGImage), ih=CGImageGetHeight(self.image.CGImage);
    CGFloat cw=b.size.width-24, ch=cw*ih/MAX(1.0,iw);
    if (_canvas.frame.size.width!=cw) {
        _canvas.frame=CGRectMake(12,12,cw,ch);
        _scroll.contentSize=CGSizeMake(b.size.width,ch+24);
        [_canvas setNeedsDisplay];
    }
    _colorBar.frame=CGRectMake(0,b.size.height-toolH-colorH,b.size.width,colorH);
}
- (UIButton *)topButton:(NSString *)icon title:(NSString *)title color:(UIColor *)color action:(SEL)sel {
    UIButton *btn=[UIButton buttonWithType:UIButtonTypeSystem];
    [btn setImage:SSEIcon(icon,22) forState:UIControlStateNormal];
    [btn setTitle:title forState:UIControlStateNormal];
    btn.tintColor=color; [btn setTitleColor:color forState:UIControlStateNormal];
    btn.titleLabel.font=[UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    [btn addTarget:self action:sel forControlEvents:UIControlEventTouchUpInside];
    return btn;
}
- (void)buildTopBar {
    UIStackView *bar=[[UIStackView alloc] initWithArrangedSubviews:@[
        [self topButton:@"close" title:@"取消" color:UIColor.whiteColor action:@selector(cancelTapped)],
        [self topButton:@"undo" title:@"撤销" color:UIColor.whiteColor action:@selector(undoTapped)],
        [UIView new],
        [self topButton:@"done" title:@"完成" color:[UIColor colorWithRed:0.3 green:0.9 blue:0.5 alpha:1] action:@selector(doneTapped)]]];
    bar.axis=UILayoutConstraintAxisHorizontal; bar.alignment=UIStackViewAlignmentCenter; bar.spacing=18;
    bar.translatesAutoresizingMaskIntoConstraints=NO;
    [self.view addSubview:bar];
    [NSLayoutConstraint activateConstraints:@[
        [bar.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:6],
        [bar.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:16],
        [bar.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-16],
        [bar.heightAnchor constraintEqualToConstant:40]]];
}
- (void)buildColorBar {
    _colorBar=[UIView new]; _colorBar.backgroundColor=[UIColor colorWithWhite:0.12 alpha:1];
    [self.view addSubview:_colorBar];
    NSArray<UIColor *> *colors=@[UIColor.redColor,UIColor.orangeColor,UIColor.yellowColor,UIColor.greenColor,
        UIColor.cyanColor,UIColor.blueColor,UIColor.purpleColor,UIColor.whiteColor,UIColor.blackColor];
    CGFloat x=14;
    for (UIColor *c in colors) {
        UIButton *dot=[UIButton buttonWithType:UIButtonTypeSystem];
        dot.frame=CGRectMake(x,11,26,26); dot.backgroundColor=c;
        dot.layer.cornerRadius=13; dot.layer.borderWidth=2; dot.layer.borderColor=UIColor.whiteColor.CGColor;
        dot.tag=[colors indexOfObject:c];
        [dot addTarget:self action:@selector(colorTapped:) forControlEvents:UIControlEventTouchUpInside];
        [_colorBar addSubview:dot]; x+=34;
    }
    _widthSlider=[UISlider new];
    _widthSlider.minimumValue=1; _widthSlider.maximumValue=16; _widthSlider.value=_widthPt;
    [_widthSlider addTarget:self action:@selector(widthChanged:) forControlEvents:UIControlEventValueChanged];
    [_colorBar addSubview:_widthSlider];
}
- (void)buildToolBar {
    UIView *bar=[UIView new]; bar.backgroundColor=[UIColor colorWithWhite:0.12 alpha:1];
    bar.translatesAutoresizingMaskIntoConstraints=NO;
    [self.view addSubview:bar];
    [NSLayoutConstraint activateConstraints:@[
        [bar.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [bar.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [bar.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [bar.heightAnchor constraintEqualToConstant:86]]];
    UIStackView *row=[UIStackView new];
    row.axis=UILayoutConstraintAxisHorizontal; row.distribution=UIStackViewDistributionFillEqually;
    row.translatesAutoresizingMaskIntoConstraints=NO;
    [bar addSubview:row];
    [NSLayoutConstraint activateConstraints:@[
        [row.topAnchor constraintEqualToAnchor:bar.topAnchor constant:6],
        [row.leadingAnchor constraintEqualToAnchor:bar.leadingAnchor constant:8],
        [row.trailingAnchor constraintEqualToAnchor:bar.trailingAnchor constant:-8],
        [row.heightAnchor constraintEqualToConstant:74]]];
    NSMutableArray *buttons=[NSMutableArray array], *tiles=[NSMutableArray array];
    for (NSArray *def in [self toolDefs]) {
        UIColor *color=def[2];
        UIView *cell=[UIView new];
        UIView *tile=[UIView new];
        tile.backgroundColor=[color colorWithAlphaComponent:0.18];
        tile.layer.cornerRadius=12; tile.translatesAutoresizingMaskIntoConstraints=NO;
        [cell addSubview:tile];
        UIImageView *iv=[[UIImageView alloc] initWithImage:SSEIcon(def[0],26)];
        iv.tintColor=color; iv.translatesAutoresizingMaskIntoConstraints=NO;
        [tile addSubview:iv];
        UILabel *label=[UILabel new]; label.text=def[1];
        label.font=[UIFont systemFontOfSize:11 weight:UIFontWeightMedium];
        label.textColor=UIColor.whiteColor; label.textAlignment=NSTextAlignmentCenter;
        label.translatesAutoresizingMaskIntoConstraints=NO;
        [cell addSubview:label];
        UIButton *btn=[UIButton buttonWithType:UIButtonTypeCustom];
        btn.tag=[buttons count]; btn.translatesAutoresizingMaskIntoConstraints=NO;
        [btn addTarget:self action:@selector(toolTapped:) forControlEvents:UIControlEventTouchUpInside];
        [cell addSubview:btn];
        [NSLayoutConstraint activateConstraints:@[
            [tile.topAnchor constraintEqualToAnchor:cell.topAnchor],
            [tile.centerXAnchor constraintEqualToAnchor:cell.centerXAnchor],
            [tile.widthAnchor constraintEqualToConstant:46],[tile.heightAnchor constraintEqualToConstant:46],
            [iv.centerXAnchor constraintEqualToAnchor:tile.centerXAnchor],
            [iv.centerYAnchor constraintEqualToAnchor:tile.centerYAnchor],
            [label.topAnchor constraintEqualToAnchor:tile.bottomAnchor constant:3],
            [label.leadingAnchor constraintEqualToAnchor:cell.leadingAnchor],
            [label.trailingAnchor constraintEqualToAnchor:cell.trailingAnchor],
            [btn.topAnchor constraintEqualToAnchor:cell.topAnchor],
            [btn.leadingAnchor constraintEqualToAnchor:cell.leadingAnchor],
            [btn.trailingAnchor constraintEqualToAnchor:cell.trailingAnchor],
            [btn.bottomAnchor constraintEqualToAnchor:cell.bottomAnchor]]];
        [row addArrangedSubview:cell];
        [buttons addObject:btn]; [tiles addObject:tile];
    }
    _toolButtons=buttons; _toolTiles=tiles;
}
- (void)layoutColorBar {
    CGFloat w=self.view.bounds.size.width;
    _widthSlider.frame=CGRectMake(w-130,8,116,32);
}
- (void)viewWillLayoutSubviews { [super viewWillLayoutSubviews]; [self layoutColorBar]; }
- (void)selectTool:(NSInteger)idx {
    _tool=(SSETool)idx;
    NSArray *defs=[self toolDefs];
    for (NSInteger i=0;i<(NSInteger)_toolTiles.count;i++) {
        UIColor *c=defs[i][2];
        _toolTiles[i].backgroundColor=[c colorWithAlphaComponent:i==idx?0.45:0.18];
        _toolTiles[i].layer.borderWidth=i==idx?1.5:0;
        _toolTiles[i].layer.borderColor=c.CGColor;
    }
    _scroll.panGestureRecognizer.enabled=(_tool==SSEToolMove);
    _scroll.pinchGestureRecognizer.enabled=YES;
}
- (void)toolTapped:(UIButton *)b { [self selectTool:b.tag]; }
- (void)colorTapped:(UIButton *)b {
    NSArray<UIColor *> *colors=@[UIColor.redColor,UIColor.orangeColor,UIColor.yellowColor,UIColor.greenColor,
        UIColor.cyanColor,UIColor.blueColor,UIColor.purpleColor,UIColor.whiteColor,UIColor.blackColor];
    _color=colors[b.tag];
}
- (void)widthChanged:(UISlider *)s { _widthPt=s.value; }
- (CGPoint)imagePoint:(CGPoint)p {
    CGFloat sx=[_canvas scaleX];
    return CGPointMake(p.x*sx,p.y*sx);
}
- (void)drawPan:(UIPanGestureRecognizer *)g {
    if (_tool==SSEToolMove || _tool==SSEToolText) return;
    CGPoint p=[self imagePoint:[g locationInView:_canvas]];
    CGFloat sx=[_canvas scaleX];
    if (g.state==UIGestureRecognizerStateBegan) {
        _drawing=YES; _startImg=p;
        SSEAnnotation *a=[SSEAnnotation new];
        a.tool=_tool; a.color=_color;
        a.width=(_tool==SSEToolHighlight?_widthPt*3:_widthPt)*sx/_scroll.zoomScale;
        [a.points addObject:[NSValue valueWithCGPoint:p]];
        a.rect=CGRectMake(p.x,p.y,0,0);
        _canvas.current=a;
    } else if (_drawing && (g.state==UIGestureRecognizerStateChanged || g.state==UIGestureRecognizerStateEnded)) {
        SSEAnnotation *a=_canvas.current;
        [a.points addObject:[NSValue valueWithCGPoint:p]];
        a.rect=CGRectMake(MIN(_startImg.x,p.x),MIN(_startImg.y,p.y),fabs(p.x-_startImg.x),fabs(p.y-_startImg.y));
        if (g.state==UIGestureRecognizerStateEnded) {
            if (a.tool==SSEToolPen || a.tool==SSEToolHighlight || (a.rect.size.width>4 && a.rect.size.height>4) || a.tool==SSEToolArrow)
                [_canvas.annotations addObject:a];
            _canvas.current=nil; _drawing=NO;
        }
        [_canvas setNeedsDisplay];
    } else if (g.state==UIGestureRecognizerStateCancelled || g.state==UIGestureRecognizerStateFailed) {
        _canvas.current=nil; _drawing=NO; [_canvas setNeedsDisplay];
    }
}
- (void)canvasTap:(UITapGestureRecognizer *)g {
    if (_tool!=SSEToolText) return;
    CGPoint p=[self imagePoint:[g locationInView:_canvas]];
    UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"添加文字" message:nil preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *tf){ tf.placeholder=@"输入文字"; }];
    __weak typeof(self) weak=self;
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:^(UIAlertAction *act){
        __strong typeof(weak) strong=weak; if(!strong) return;
        NSString *text=alert.textFields.firstObject.text;
        if (!text.length) return;
        SSEAnnotation *a=[SSEAnnotation new];
        a.tool=SSEToolText; a.color=strong->_color; a.text=text;
        CGFloat sx=[strong->_canvas scaleX];
        a.width=strong->_widthPt*sx/strong->_scroll.zoomScale;
        CGFloat fs=a.width*6;
        CGSize size=[text sizeWithAttributes:@{NSFontAttributeName:[UIFont systemFontOfSize:fs weight:UIFontWeightSemibold]}];
        a.rect=CGRectMake(p.x,p.y,size.width+8,size.height+8);
        [strong->_canvas.annotations addObject:a];
        [strong->_canvas setNeedsDisplay];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}
- (UIView *)viewForZoomingInScrollView:(UIScrollView *)sv { return _canvas; }
- (void)undoTapped {
    if (_canvas.annotations.count) [_canvas.annotations removeLastObject];
    [_canvas setNeedsDisplay];
}
- (void)cancelTapped { if (self.completion) self.completion(nil); }
- (void)doneTapped {
    UIImage *out=_canvas.annotations.count?[_canvas renderedImage]:self.image;
    if (self.completion) self.completion(out);
}
@end

static UIWindow *gSSEWindow=nil;
void SSShowLongEditor(UIImage *image, UIWindowScene *scene, void (^completion)(UIImage *)) {
    if (!image) { if (completion) completion(nil); return; }
    SSEditorController *vc=[SSEditorController new];
    vc.image=image;
    __block void (^done)(UIImage *)=completion;
    vc.completion=^(UIImage *edited){
        UIWindow *w=gSSEWindow; gSSEWindow=nil;
        if (w) { w.hidden=YES; w.rootViewController=nil; }
        if (done) done(edited);
    };
    UIWindow *window=scene?[[UIWindow alloc] initWithWindowScene:scene]
                          :[[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    window.frame=scene?scene.coordinateSpace.bounds:UIScreen.mainScreen.bounds;
    window.windowLevel=UIWindowLevelAlert+1000;
    window.rootViewController=vc;
    window.hidden=NO;
    [window makeKeyAndVisible];
    gSSEWindow=window;
}
